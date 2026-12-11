import AppKit
import Foundation
import Metal
import MetalKit
import CoreGraphics

struct CameraState {
    var yaw: Float = 0.0     // degrees: -180 ... 180
    var pitch: Float = 0.0   // degrees: -90 ... 90
    var roll: Float = 0.0    // degrees: -180 ... 180
    var fov: Float = 75.0    // degrees: 15 ... 120

    func basisVectors() -> (forward: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>, tanHalfFov: Float) {
        let psi = yaw * .pi / 180.0
        let theta = pitch * .pi / 180.0
        let rho = roll * .pi / 180.0

        let f = SIMD3<Float>(
            cos(theta) * sin(psi),
            sin(theta),
            cos(theta) * cos(psi)
        )
        let r0 = SIMD3<Float>(cos(psi), 0.0, -sin(psi))
        let u0 = simd_cross(f, r0)

        let r = r0 * cos(rho) + u0 * sin(rho)
        let u = -r0 * sin(rho) + u0 * cos(rho)
        let tanHalf = tan((fov * 0.5) * .pi / 180.0)
        return (simd_normalize(f), simd_normalize(r), simd_normalize(u), tanHalf)
    }
}

struct ExportedPatchRecord {
    let index: Int
    let fileURL: URL
    let camera: CameraState
    let width: Int
    let height: Int
    let originalHash: String
}

struct PreviewUniformsSwift {
    var camForward: SIMD3<Float>
    var camRight: SIMD3<Float>
    var camUp: SIMD3<Float>
    var tanHalfFov: Float
    var mode: Int32
}

struct PatchUniformsSwift {
    var camForward: SIMD3<Float>
    var camRight: SIMD3<Float>
    var camUp: SIMD3<Float>
    var tanHalfFov: Float
    var srcWidth: Int32
    var srcHeight: Int32
    var dstWidth: Int32
    var dstHeight: Int32
    var is16Bit: Int32
    var cubeLayout: Int32
    var faceSize: Int32
    var targetFace: Int32
    var featherWidth: Float
}

final class PanoramaEngine {
    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    let previewPipeline: MTLRenderPipelineState
    let exportPipeline: MTLComputePipelineState
    let importEquiPipeline: MTLComputePipelineState
    let importCubePipeline: MTLComputePipelineState

    var batchQueue: [BatchPanoramaItem] = []
    var currentBatchIndex: Int = 0

    var source: PanoramaSource?
    var fullResBuffer: MTLBuffer?
    var previewEquiTexture: MTLTexture?
    var previewCubeTexture: MTLTexture?

    var exportedPatches: [ExportedPatchRecord] = []
    private var nextExportIndex: Int = 1

    init() throws {
        guard let dev = MTLCreateSystemDefaultDevice(),
              let queue = dev.makeCommandQueue() else {
            throw NSError(domain: "PanoViewExtractor", code: 10, userInfo: [NSLocalizedDescriptionKey: "Metal GPU is not supported on this Mac."])
        }
        self.device = dev
        self.commandQueue = queue

        let library: MTLLibrary
        if let bundleLib = try? dev.makeDefaultLibrary(bundle: .main) {
            library = bundleLib
        } else if let shaderURL = Bundle.main.url(forResource: "Shaders", withExtension: "metal"),
                  let shaderSource = try? String(contentsOf: shaderURL, encoding: .utf8) {
            library = try dev.makeLibrary(source: shaderSource, options: nil)
        } else {
            throw NSError(domain: "PanoViewExtractor", code: 11, userInfo: [NSLocalizedDescriptionKey: "Shaders.metal not found in application bundle."])
        }

        guard let vFunc = library.makeFunction(name: "fullscreenVertex"),
              let fFunc = library.makeFunction(name: "previewFragment"),
              let expFunc = library.makeFunction(name: "exportPatchKernel"),
              let impEquiFunc = library.makeFunction(name: "importEquiPatchKernel"),
              let impCubeFunc = library.makeFunction(name: "importCubePatchKernel") else {
            throw NSError(domain: "PanoViewExtractor", code: 12, userInfo: [NSLocalizedDescriptionKey: "Missing required shader functions in Shaders.metal."])
        }

        let rDesc = MTLRenderPipelineDescriptor()
        rDesc.vertexFunction = vFunc
        rDesc.fragmentFunction = fFunc
        rDesc.colorAttachments[0].pixelFormat = .bgra8Unorm

        self.previewPipeline = try dev.makeRenderPipelineState(descriptor: rDesc)
        self.exportPipeline = try dev.makeComputePipelineState(function: expFunc)
        self.importEquiPipeline = try dev.makeComputePipelineState(function: impEquiFunc)
        self.importCubePipeline = try dev.makeComputePipelineState(function: impCubeFunc)
    }

    func trashPendingExportedPatches() {
        guard !exportedPatches.isEmpty else { return }
        for rec in exportedPatches {
            try? FileManager.default.trashItem(at: rec.fileURL, resultingItemURL: nil)
        }
        exportedPatches.removeAll()
        nextExportIndex = 1
    }

    func releaseLoadedPanoramaMemory() {
        source = nil
        fullResBuffer = nil
        previewEquiTexture = nil
        previewCubeTexture = nil
    }

    func clearAll() {
        trashPendingExportedPatches()
        batchQueue.removeAll()
        currentBatchIndex = 0
        releaseLoadedPanoramaMemory()
    }

    @discardableResult
    func appendToBatch(from urls: [URL]) throws -> Int {
        let items = ImageIOEngine.discoverBatchItems(from: urls)
        guard !items.isEmpty else {
            throw NSError(domain: "PanoViewExtractor", code: 1, userInfo: [NSLocalizedDescriptionKey: "No valid JPG or TIF panoramas found."])
        }
        self.batchQueue.append(contentsOf: items)
        return items.count
    }

    func startBatch(from urls: [URL]) throws -> PanoramaSource {
        let items = ImageIOEngine.discoverBatchItems(from: urls)
        guard !items.isEmpty else {
            throw NSError(domain: "PanoViewExtractor", code: 1, userInfo: [NSLocalizedDescriptionKey: "No valid JPG or TIF panoramas found."])
        }
        trashPendingExportedPatches()
        self.batchQueue = items
        self.currentBatchIndex = 0
        return try loadBatchItem(at: 0)
    }

    func loadBatchItem(at index: Int) throws -> PanoramaSource {
        guard index >= 0 && index < batchQueue.count else {
            throw NSError(domain: "PanoViewExtractor", code: 14, userInfo: [NSLocalizedDescriptionKey: "Invalid batch index."])
        }
        self.currentBatchIndex = index
        let src = try ImageIOEngine.loadPanorama(from: batchQueue[index])

        let buffer = src.rawData.withUnsafeBytes { ptr -> MTLBuffer? in
            guard let base = ptr.baseAddress else { return nil }
            return device.makeBuffer(bytes: base, length: src.rawData.count, options: .storageModeShared)
        }
        guard let validBuffer = buffer else {
            throw NSError(domain: "PanoViewExtractor", code: 13, userInfo: [NSLocalizedDescriptionKey: "Insufficient GPU memory to load panorama."])
        }

        self.source = src
        self.fullResBuffer = validBuffer
        self.exportedPatches.removeAll()
        self.nextExportIndex = 1
        self.previewEquiTexture = nil
        self.previewCubeTexture = nil

        try buildPreviewTextures(for: src)
        return src
    }

    var hasNextBatchItem: Bool {
        return (currentBatchIndex + 1) < batchQueue.count
    }

    func renderPreviewSnapshot(camera: CameraState, size: Int) -> NSImage? {
        guard source != nil, size > 0 else { return nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        desc.usage = [.renderTarget]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc),
              let cmd = commandQueue.makeCommandBuffer() else { return nil }

        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = tex
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].storeAction = .store
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0.095, green: 0.095, blue: 0.110, alpha: 1.0)

        guard let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else { return nil }
        let basis = camera.basisVectors()
        let mode: Int32 = (previewEquiTexture != nil) ? 0 : 1
        var uniforms = PreviewUniformsSwift(
            camForward: basis.forward,
            camRight: basis.right,
            camUp: basis.up,
            tanHalfFov: basis.tanHalfFov,
            mode: mode
        )
        enc.setRenderPipelineState(previewPipeline)
        if let eqTex = previewEquiTexture {
            enc.setFragmentTexture(eqTex, index: 0)
        }
        if let cuTex = previewCubeTexture {
            enc.setFragmentTexture(cuTex, index: 1)
        }
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<PreviewUniformsSwift>.stride, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()

        cmd.commit()
        cmd.waitUntilCompleted()

        let bytesPerRow = size * 4
        var data = Data(count: size * bytesPerRow)
        data.withUnsafeMutableBytes { ptr in
            if let base = ptr.baseAddress {
                tex.getBytes(base, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
            }
        }
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let provider = CGDataProvider(data: data as CFData),
              let cgImg = CGImage(
                  width: size,
                  height: size,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: bytesPerRow,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              ) else { return nil }
        return NSImage(cgImage: cgImg, size: NSSize(width: size, height: size))
    }

    private func buildPreviewTextures(for src: PanoramaSource) throws {
        switch src.format {
        case .equirectangular:
            let maxPreviewW = 8192
            let scale = src.width > maxPreviewW ? Double(maxPreviewW) / Double(src.width) : 1.0
            let pw = max(64, Int(round(Double(src.width) * scale)))
            let ph = max(32, Int(round(Double(src.height) * scale)))

            let rgba8 = makeDownsampledPreviewRGBA8(
                rawData: src.rawData,
                srcW: src.width,
                srcH: src.height,
                cropRect: CGRect(x: 0, y: 0, width: src.width, height: src.height),
                dstW: pw,
                dstH: ph,
                is16Bit: src.is16Bit
            )

            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: pw, height: ph, mipmapped: false)
            desc.usage = [.shaderRead]
            guard let tex = device.makeTexture(descriptor: desc) else { return }
            rgba8.withUnsafeBytes { ptr in
                if let base = ptr.baseAddress {
                    tex.replace(region: MTLRegionMake2D(0, 0, pw, ph), mipmapLevel: 0, withBytes: base, bytesPerRow: pw * 4)
                }
            }
            self.previewEquiTexture = tex

        case .cubeSixFiles, .cubeSingleLayout:
            let layout: Int
            switch src.format {
            case .cubeSixFiles: layout = 1
            case .cubeSingleLayout(let l, _): layout = l
            default: layout = 1
            }

            let previewFace = min(src.faceSize, 2048)
            let desc = MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: .rgba8Unorm, size: previewFace, mipmapped: false)
            desc.usage = [.shaderRead]
            guard let cubeTex = device.makeTexture(descriptor: desc) else { return }

            for face in 0..<6 {
                let rect = cubeFaceRect(face: face, layout: layout, faceSize: src.faceSize)
                let faceRGBA8 = makeDownsampledPreviewRGBA8(
                    rawData: src.rawData,
                    srcW: src.width,
                    srcH: src.height,
                    cropRect: rect,
                    dstW: previewFace,
                    dstH: previewFace,
                    is16Bit: src.is16Bit
                )
                faceRGBA8.withUnsafeBytes { ptr in
                    if let base = ptr.baseAddress {
                        cubeTex.replace(
                            region: MTLRegionMake2D(0, 0, previewFace, previewFace),
                            mipmapLevel: 0,
                            slice: face,
                            withBytes: base,
                            bytesPerRow: previewFace * 4,
                            bytesPerImage: previewFace * previewFace * 4
                        )
                    }
                }
            }
            self.previewCubeTexture = cubeTex
        }
    }

    private func cubeFaceRect(face: Int, layout: Int, faceSize: Int) -> CGRect {
        switch layout {
        case 1: return CGRect(x: 0, y: face * faceSize, width: faceSize, height: faceSize)
        case 2: return CGRect(x: face * faceSize, y: 0, width: faceSize, height: faceSize)
        case 3: return CGRect(x: 0, y: face * faceSize, width: faceSize, height: faceSize)
        case 4:
            switch face {
            case 4: return CGRect(x: faceSize, y: 0, width: faceSize, height: faceSize)
            case 3: return CGRect(x: 0, y: faceSize, width: faceSize, height: faceSize)
            case 0: return CGRect(x: faceSize, y: faceSize, width: faceSize, height: faceSize)
            case 1: return CGRect(x: 2 * faceSize, y: faceSize, width: faceSize, height: faceSize)
            case 2: return CGRect(x: 3 * faceSize, y: faceSize, width: faceSize, height: faceSize)
            default: return CGRect(x: faceSize, y: 2 * faceSize, width: faceSize, height: faceSize)
            }
        default:
            switch face {
            case 4: return CGRect(x: faceSize, y: 0, width: faceSize, height: faceSize)
            case 3: return CGRect(x: 0, y: faceSize, width: faceSize, height: faceSize)
            case 0: return CGRect(x: faceSize, y: faceSize, width: faceSize, height: faceSize)
            case 1: return CGRect(x: 2 * faceSize, y: faceSize, width: faceSize, height: faceSize)
            case 5: return CGRect(x: faceSize, y: 2 * faceSize, width: faceSize, height: faceSize)
            default: return CGRect(x: faceSize, y: 3 * faceSize, width: faceSize, height: faceSize)
            }
        }
    }

    private func makeDownsampledPreviewRGBA8(
        rawData: Data,
        srcW: Int,
        srcH: Int,
        cropRect: CGRect,
        dstW: Int,
        dstH: Int,
        is16Bit: Bool
    ) -> Data {
        var out = Data(count: dstW * dstH * 4)
        let cx = Int(cropRect.origin.x)
        let cy = Int(cropRect.origin.y)
        let cw = Int(cropRect.size.width)
        let ch = Int(cropRect.size.height)

        rawData.withUnsafeBytes { srcRaw in
            out.withUnsafeMutableBytes { dstRaw in
                let dst = dstRaw.bindMemory(to: UInt8.self)
                if is16Bit {
                    let src = srcRaw.bindMemory(to: UInt16.self)
                    for y in 0..<dstH {
                        let sy = cy + min(ch - 1, Int((Double(y) + 0.5) * Double(ch) / Double(dstH)))
                        for x in 0..<dstW {
                            let sx = cx + min(cw - 1, Int((Double(x) + 0.5) * Double(cw) / Double(dstW)))
                            let sIdx = (sy * srcW + sx) * 4
                            let dIdx = (y * dstW + x) * 4
                            dst[dIdx + 0] = UInt8(src[sIdx + 0] >> 8)
                            dst[dIdx + 1] = UInt8(src[sIdx + 1] >> 8)
                            dst[dIdx + 2] = UInt8(src[sIdx + 2] >> 8)
                            dst[dIdx + 3] = 255
                        }
                    }
                } else {
                    let src = srcRaw.bindMemory(to: UInt8.self)
                    for y in 0..<dstH {
                        let sy = cy + min(ch - 1, Int((Double(y) + 0.5) * Double(ch) / Double(dstH)))
                        for x in 0..<dstW {
                            let sx = cx + min(cw - 1, Int((Double(x) + 0.5) * Double(cw) / Double(dstW)))
                            let sIdx = (sy * srcW + sx) * 4
                            let dIdx = (y * dstW + x) * 4
                            dst[dIdx + 0] = src[sIdx + 0]
                            dst[dIdx + 1] = src[sIdx + 1]
                            dst[dIdx + 2] = src[sIdx + 2]
                            dst[dIdx + 3] = 255
                        }
                    }
                }
            }
        }
        return out
    }

    func exportCurrentView(camera: CameraState) throws -> ExportedPatchRecord {
        guard let src = source, let srcBuf = fullResBuffer else {
            throw NSError(domain: "PanoViewExtractor", code: 20, userInfo: [NSLocalizedDescriptionKey: "Load a panorama first."])
        }

        let equivEquiWidth: Double
        let cubeLayout: Int32
        switch src.format {
        case .equirectangular:
            equivEquiWidth = Double(src.width)
            cubeLayout = 0
        case .cubeSixFiles:
            equivEquiWidth = Double(src.faceSize) * 4.0
            cubeLayout = 1
        case .cubeSingleLayout(let layout, let fSize):
            equivEquiWidth = Double(fSize) * 4.0
            cubeLayout = Int32(layout)
        }

        let basis = camera.basisVectors()
        let exactSize = (equivEquiWidth / Double.pi) * Double(basis.tanHalfFov)
        let patchSize = max(256, min(16384, Int(round(exactSize))))

        let bytesPerPixel = src.is16Bit ? 8 : 4
        let outByteCount = patchSize * patchSize * bytesPerPixel
        guard let dstBuf = device.makeBuffer(length: outByteCount, options: .storageModeShared),
              let dummyBuf = device.makeBuffer(length: 16, options: .storageModeShared) else {
            throw NSError(domain: "PanoViewExtractor", code: 21, userInfo: [NSLocalizedDescriptionKey: "Insufficient GPU memory to export view."])
        }

        var uniforms = PatchUniformsSwift(
            camForward: basis.forward,
            camRight: basis.right,
            camUp: basis.up,
            tanHalfFov: basis.tanHalfFov,
            srcWidth: Int32(src.width),
            srcHeight: Int32(src.height),
            dstWidth: Int32(patchSize),
            dstHeight: Int32(patchSize),
            is16Bit: src.is16Bit ? 1 : 0,
            cubeLayout: cubeLayout,
            faceSize: Int32(src.faceSize),
            targetFace: -1,
            featherWidth: 0.06
        )

        guard let cmd = commandQueue.makeCommandBuffer(),
              let enc = cmd.makeComputeCommandEncoder() else {
            throw NSError(domain: "PanoViewExtractor", code: 22, userInfo: [NSLocalizedDescriptionKey: "Metal GPU command queue error."])
        }

        enc.setComputePipelineState(exportPipeline)
        enc.setBuffer(src.is16Bit ? dummyBuf : srcBuf, offset: 0, index: 0)
        enc.setBuffer(src.is16Bit ? srcBuf : dummyBuf, offset: 0, index: 1)
        enc.setBuffer(src.is16Bit ? dummyBuf : dstBuf, offset: 0, index: 2)
        enc.setBuffer(src.is16Bit ? dstBuf : dummyBuf, offset: 0, index: 3)
        enc.setBytes(&uniforms, length: MemoryLayout<PatchUniformsSwift>.stride, index: 4)

        let w = exportPipeline.threadExecutionWidth
        let h = max(1, exportPipeline.maxTotalThreadsPerThreadgroup / w)
        let threadsPerGroup = MTLSize(width: w, height: h, depth: 1)
        let threadsPerGrid = MTLSize(width: patchSize, height: patchSize, depth: 1)
        enc.dispatchThreads(threadsPerGrid, threadsPerThreadgroup: threadsPerGroup)
        enc.endEncoding()

        cmd.commit()
        cmd.waitUntilCompleted()

        let outData = Data(bytes: dstBuf.contents(), count: outByteCount)

        var idx = nextExportIndex
        var tempURL = src.directoryURL.appendingPathComponent("\(src.baseName)_temp\(idx).tif")
        while FileManager.default.fileExists(atPath: tempURL.path) {
            idx += 1
            tempURL = src.directoryURL.appendingPathComponent("\(src.baseName)_temp\(idx).tif")
        }
        nextExportIndex = idx + 1

        try ImageIOEngine.writeLZW_TIFF(
            rawData: outData,
            width: patchSize,
            height: patchSize,
            is16Bit: src.is16Bit,
            colorSpace: src.colorSpace,
            metadata: nil,
            properties: nil,
            to: tempURL
        )

        let hash = ImageIOEngine.sha256Hex(of: tempURL) ?? ""
        let record = ExportedPatchRecord(
            index: idx,
            fileURL: tempURL,
            camera: camera,
            width: patchSize,
            height: patchSize,
            originalHash: hash
        )
        exportedPatches.append(record)
        return record
    }

    func importAllPatchesAndSave() throws -> (outputNames: [String], appliedCount: Int, skippedUnchangedCount: Int) {
        guard let src = source else {
            throw NSError(domain: "PanoViewExtractor", code: 30, userInfo: [NSLocalizedDescriptionKey: "No panorama loaded."])
        }
        guard !exportedPatches.isEmpty else {
            throw NSError(domain: "PanoViewExtractor", code: 31, userInfo: [NSLocalizedDescriptionKey: "No exported temp files available to import."])
        }

        var validTasks: [(record: ExportedPatchRecord, image: LoadedImageBuffer, modified: Bool)] = []
        for rec in exportedPatches {
            guard FileManager.default.fileExists(atPath: rec.fileURL.path) else {
                throw NSError(domain: "PanoViewExtractor", code: 32, userInfo: [NSLocalizedDescriptionKey: "Temp file not found: \(rec.fileURL.lastPathComponent)"])
            }
            let currentHash = ImageIOEngine.sha256Hex(of: rec.fileURL) ?? ""
            let isModified = (currentHash != rec.originalHash)
            let loadedPatch = try ImageIOEngine.loadSingleImage(url: rec.fileURL)

            if loadedPatch.width != rec.width || loadedPatch.height != rec.height {
                throw NSError(
                    domain: "PanoViewExtractor",
                    code: 33,
                    userInfo: [NSLocalizedDescriptionKey: "Resolution mismatch in \(rec.fileURL.lastPathComponent) (\(loadedPatch.width)×\(loadedPatch.height) instead of \(rec.width)×\(rec.height)). Restore original dimensions before importing."]
                )
            }
            validTasks.append((rec, loadedPatch, isModified))
        }

        guard let workingPanoBuf = src.rawData.withUnsafeBytes({ ptr -> MTLBuffer? in
            guard let base = ptr.baseAddress else { return nil }
            return device.makeBuffer(bytes: base, length: src.rawData.count, options: .storageModeShared)
        }),
        let dummyBuf = device.makeBuffer(length: 16, options: .storageModeShared) else {
            throw NSError(domain: "PanoViewExtractor", code: 34, userInfo: [NSLocalizedDescriptionKey: "Insufficient GPU memory to stitch panorama."])
        }

        let cubeLayout: Int32
        switch src.format {
        case .equirectangular: cubeLayout = 0
        case .cubeSixFiles: cubeLayout = 1
        case .cubeSingleLayout(let layout, _): cubeLayout = Int32(layout)
        }

        let pipeline = (cubeLayout == 0) ? importEquiPipeline : importCubePipeline
        var appliedCount = 0
        var skippedCount = 0

        for task in validTasks {
            if !task.modified {
                skippedCount += 1
                continue
            }

            let patchDataForSourceDepth: Data
            if task.image.is16Bit == src.is16Bit {
                patchDataForSourceDepth = task.image.rawData
            } else if src.is16Bit && !task.image.is16Bit {
                var promoted = Data(count: task.image.width * task.image.height * 8)
                task.image.rawData.withUnsafeBytes { sRaw in
                    promoted.withUnsafeMutableBytes { dRaw in
                        let s = sRaw.bindMemory(to: UInt8.self)
                        let d = dRaw.bindMemory(to: UInt16.self)
                        for i in 0..<s.count {
                            d[i] = UInt16(s[i]) * 257
                        }
                    }
                }
                patchDataForSourceDepth = promoted
            } else {
                var demoted = Data(count: task.image.width * task.image.height * 4)
                task.image.rawData.withUnsafeBytes { sRaw in
                    demoted.withUnsafeMutableBytes { dRaw in
                        let s = sRaw.bindMemory(to: UInt16.self)
                        let d = dRaw.bindMemory(to: UInt8.self)
                        for i in 0..<s.count {
                            d[i] = UInt8(s[i] >> 8)
                        }
                    }
                }
                patchDataForSourceDepth = demoted
            }

            guard let patchBuf = patchDataForSourceDepth.withUnsafeBytes({ ptr -> MTLBuffer? in
                guard let base = ptr.baseAddress else { return nil }
                return device.makeBuffer(bytes: base, length: patchDataForSourceDepth.count, options: .storageModeShared)
            }) else {
                throw NSError(domain: "PanoViewExtractor", code: 35, userInfo: [NSLocalizedDescriptionKey: "Insufficient GPU memory for file \(task.record.fileURL.lastPathComponent)."])
            }

            let basis = task.record.camera.basisVectors()
            var uniforms = PatchUniformsSwift(
                camForward: basis.forward,
                camRight: basis.right,
                camUp: basis.up,
                tanHalfFov: basis.tanHalfFov,
                srcWidth: Int32(task.record.width),
                srcHeight: Int32(task.record.height),
                dstWidth: Int32(src.width),
                dstHeight: Int32(src.height),
                is16Bit: src.is16Bit ? 1 : 0,
                cubeLayout: cubeLayout,
                faceSize: Int32(src.faceSize),
                targetFace: -1,
                featherWidth: 0.06
            )

            guard let cmd = commandQueue.makeCommandBuffer(),
                  let enc = cmd.makeComputeCommandEncoder() else {
                throw NSError(domain: "PanoViewExtractor", code: 36, userInfo: [NSLocalizedDescriptionKey: "Metal GPU command queue error during import."])
            }

            enc.setComputePipelineState(pipeline)
            enc.setBuffer(src.is16Bit ? dummyBuf : patchBuf, offset: 0, index: 0)
            enc.setBuffer(src.is16Bit ? patchBuf : dummyBuf, offset: 0, index: 1)
            enc.setBuffer(src.is16Bit ? dummyBuf : workingPanoBuf, offset: 0, index: 2)
            enc.setBuffer(src.is16Bit ? workingPanoBuf : dummyBuf, offset: 0, index: 3)
            enc.setBytes(&uniforms, length: MemoryLayout<PatchUniformsSwift>.stride, index: 4)

            let w = pipeline.threadExecutionWidth
            let h = max(1, pipeline.maxTotalThreadsPerThreadgroup / w)
            enc.dispatchThreads(
                MTLSize(width: src.width, height: src.height, depth: 1),
                threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1)
            )
            enc.endEncoding()
            cmd.commit()
            cmd.waitUntilCompleted()

            appliedCount += 1
        }

        let finalData = Data(bytes: workingPanoBuf.contents(), count: src.rawData.count)
        var writtenNames: [String] = []
        var writtenURLs: [URL] = []

        switch src.format {
        case .equirectangular, .cubeSingleLayout:
            let outURL = src.directoryURL.appendingPathComponent("\(src.baseName)_edit.tif")
            try ImageIOEngine.writeLZW_TIFF(
                rawData: finalData,
                width: src.width,
                height: src.height,
                is16Bit: src.is16Bit,
                colorSpace: src.colorSpace,
                metadata: src.metadata,
                properties: src.properties,
                to: outURL
            )
            writtenNames.append(outURL.lastPathComponent)
            writtenURLs.append(outURL)

        case .cubeSixFiles(let faceURLs):
            let bytesPerPixel = src.is16Bit ? 8 : 4
            let faceBytes = src.faceSize * src.faceSize * bytesPerPixel
            for i in 0..<6 {
                let start = i * faceBytes
                let end = start + faceBytes
                let slice = finalData.subdata(in: start..<end)
                let origFaceName = faceURLs[i].deletingPathExtension().lastPathComponent
                let outFaceURL = src.directoryURL.appendingPathComponent("\(origFaceName)_edit.tif")
                let fMeta = (i < src.faceMetadata.count) ? src.faceMetadata[i] : src.metadata
                let fProps = (i < src.faceProperties.count) ? src.faceProperties[i] : src.properties

                try ImageIOEngine.writeLZW_TIFF(
                    rawData: slice,
                    width: src.faceSize,
                    height: src.faceSize,
                    is16Bit: src.is16Bit,
                    colorSpace: src.colorSpace,
                    metadata: fMeta,
                    properties: fProps,
                    to: outFaceURL
                )
                writtenNames.append(outFaceURL.lastPathComponent)
                writtenURLs.append(outFaceURL)
            }
        }

        // Apple Finder Tags:
        // - Final *_edit.tif output gets Green tag
        // - Original source file(s) get Orange tag if any change was applied
        for outURL in writtenURLs {
            ImageIOEngine.applyFinderTag(name: "Green", colorIndex: 2, to: outURL, replaceExisting: true)
        }
        if appliedCount > 0 {
            for origURL in src.allSourceURLs {
                ImageIOEngine.applyFinderTag(name: "Orange", colorIndex: 7, to: origURL, replaceExisting: false)
            }
        }

        // Update in-memory preview so user sees the patched panorama right before fade transition
        let updatedSource = PanoramaSource(
            primaryURL: src.primaryURL,
            allSourceURLs: src.allSourceURLs,
            directoryURL: src.directoryURL,
            baseName: src.baseName,
            format: src.format,
            width: src.width,
            height: src.height,
            faceSize: src.faceSize,
            is16Bit: src.is16Bit,
            colorSpace: src.colorSpace,
            rawData: finalData,
            metadata: src.metadata,
            properties: src.properties,
            faceMetadata: src.faceMetadata,
            faceProperties: src.faceProperties
        )
        self.source = updatedSource
        self.fullResBuffer = workingPanoBuf
        try? buildPreviewTextures(for: updatedSource)
        self.source = PanoramaSource(
            primaryURL: src.primaryURL,
            allSourceURLs: src.allSourceURLs,
            directoryURL: src.directoryURL,
            baseName: src.baseName,
            format: src.format,
            width: src.width,
            height: src.height,
            faceSize: src.faceSize,
            is16Bit: src.is16Bit,
            colorSpace: src.colorSpace,
            rawData: Data(),
            metadata: nil,
            properties: [:],
            faceMetadata: [],
            faceProperties: []
        )

        // Silently move processed temp files to Trash
        for rec in exportedPatches {
            try? FileManager.default.trashItem(at: rec.fileURL, resultingItemURL: nil)
        }
        exportedPatches.removeAll()
        nextExportIndex = 1

        return (writtenNames, appliedCount, skippedCount)
    }
}
