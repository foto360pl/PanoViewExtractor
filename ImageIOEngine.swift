import Foundation
import CoreGraphics
import ImageIO
import CryptoKit
import UniformTypeIdentifiers

enum PanoramaFormat {
    case equirectangular
    case cubeSixFiles(faceURLs: [URL]) // Ordered: 0=F, 1=R, 2=B, 3=L, 4=U, 5=D
    case cubeSingleLayout(layout: Int, faceSize: Int) // 2=6x1, 3=1x6, 4=4x3, 5=3x4
}

struct BatchPanoramaItem {
    let baseName: String
    let primaryURL: URL
    let allSourceURLs: [URL]
    let isSixCubeSet: Bool
}

struct LoadedImageBuffer {
    let width: Int
    let height: Int
    let is16Bit: Bool
    let colorSpace: CGColorSpace
    let rawData: Data
    let metadata: CGImageMetadata?
    let properties: [CFString: Any]
}

struct PanoramaSource {
    let primaryURL: URL
    let allSourceURLs: [URL]
    let directoryURL: URL
    let baseName: String
    let format: PanoramaFormat
    let width: Int
    let height: Int
    let faceSize: Int
    let is16Bit: Bool
    let colorSpace: CGColorSpace
    let rawData: Data
    let metadata: CGImageMetadata?
    let properties: [CFString: Any]
    let faceMetadata: [CGImageMetadata?]
    let faceProperties: [[CFString: Any]]
}

final class ImageIOEngine {

    static func sha256Hex(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func applyFinderTag(name: String, colorIndex: Int, to url: URL, replaceExisting: Bool) {
        let attrName = "com.apple.metadata:_kMDItemUserTags"
        let taggedString = "\(name)\n\(colorIndex)"
        var tags: [String] = []

        if !replaceExisting {
            let existingSize = url.withUnsafeFileSystemRepresentation { fsPath -> ssize_t in
                guard let fsPath = fsPath else { return -1 }
                return getxattr(fsPath, attrName, nil, 0, 0, 0)
            }
            if existingSize > 0 {
                var buf = Data(count: existingSize)
                let readBytes = buf.withUnsafeMutableBytes { ptr -> ssize_t in
                    url.withUnsafeFileSystemRepresentation { fsPath -> ssize_t in
                        guard let fsPath = fsPath, let base = ptr.baseAddress else { return -1 }
                        return getxattr(fsPath, attrName, base, existingSize, 0, 0)
                    }
                }
                if readBytes > 0,
                   let plist = try? PropertyListSerialization.propertyList(from: buf, options: [], format: nil) as? [String] {
                    tags = plist
                }
            }
        }

        if !tags.contains(taggedString) {
            tags.append(taggedString)
        }

        if let plistData = try? PropertyListSerialization.data(fromPropertyList: tags, format: .binary, options: 0) {
            _ = plistData.withUnsafeBytes { ptr -> Int32 in
                url.withUnsafeFileSystemRepresentation { fsPath -> Int32 in
                    guard let fsPath = fsPath, let base = ptr.baseAddress else { return -1 }
                    return setxattr(fsPath, attrName, base, plistData.count, 0, 0)
                }
            }
        }
    }

    static func discoverBatchItems(from droppedURLs: [URL]) -> [BatchPanoramaItem] {
        let validExts = Set(["jpg", "jpeg", "tif", "tiff"])
        var rawCandidates: [URL] = []

        for url in droppedURLs {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                if let enumerator = FileManager.default.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey, .isHiddenKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for case let fileURL as URL in enumerator {
                        if validExts.contains(fileURL.pathExtension.lowercased()) {
                            rawCandidates.append(fileURL)
                        }
                    }
                }
            } else if validExts.contains(url.pathExtension.lowercased()) {
                rawCandidates.append(url)
            }
        }

        // Filter out already generated *_edit.tif and *_tempN.tif files
        let filtered = rawCandidates.filter { url in
            let stem = url.deletingPathExtension().lastPathComponent.lowercased()
            if stem.hasSuffix("_edit") { return false }
            if stem.range(of: "_temp[0-9]+$", options: .regularExpression) != nil { return false }
            return true
        }

        // Deduplicate and sort naturally by filename/path ascending
        var uniqueByPath: [String: URL] = [:]
        for u in filtered {
            uniqueByPath[u.standardizedFileURL.path] = u
        }
        let sortedFiles = uniqueByPath.values.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }

        var claimedPaths = Set<String>()
        var items: [BatchPanoramaItem] = []

        for fileURL in sortedFiles {
            let stdPath = fileURL.standardizedFileURL.path
            if claimedPaths.contains(stdPath) { continue }

            if let cubeMatch = detectSixCubefaces(from: [fileURL]) {
                for faceURL in cubeMatch.faceURLs {
                    claimedPaths.insert(faceURL.standardizedFileURL.path)
                }
                items.append(BatchPanoramaItem(
                    baseName: cubeMatch.baseName,
                    primaryURL: cubeMatch.faceURLs[0],
                    allSourceURLs: cubeMatch.faceURLs,
                    isSixCubeSet: true
                ))
            } else {
                claimedPaths.insert(stdPath)
                let base = fileURL.deletingPathExtension().lastPathComponent
                items.append(BatchPanoramaItem(
                    baseName: base,
                    primaryURL: fileURL,
                    allSourceURLs: [fileURL],
                    isSixCubeSet: false
                ))
            }
        }

        return items.sorted {
            $0.baseName.localizedStandardCompare($1.baseName) == .orderedAscending
        }
    }

    static func loadPanorama(from item: BatchPanoramaItem) throws -> PanoramaSource {
        if item.isSixCubeSet && item.allSourceURLs.count == 6 {
            return try loadSixCubefaces(faceURLs: item.allSourceURLs, baseName: item.baseName)
        }
        return try loadPanorama(from: item.allSourceURLs)
    }

    static func loadPanorama(from droppedURLs: [URL]) throws -> PanoramaSource {
        let validExts = Set(["jpg", "jpeg", "tif", "tiff"])
        let files = droppedURLs.filter { validExts.contains($0.pathExtension.lowercased()) }
        guard let first = files.first else {
            throw NSError(domain: "PanoViewExtractor", code: 1, userInfo: [NSLocalizedDescriptionKey: "Only JPG and TIF files are supported."])
        }

        if let cubeMatch = detectSixCubefaces(from: files) {
            return try loadSixCubefaces(faceURLs: cubeMatch.faceURLs, baseName: cubeMatch.baseName)
        }

        let loaded = try loadSingleImage(url: first)
        let baseName = first.deletingPathExtension().lastPathComponent
        let dir = first.deletingLastPathComponent()

        if loaded.width == 6 * loaded.height {
            return PanoramaSource(
                primaryURL: first, allSourceURLs: [first], directoryURL: dir, baseName: baseName,
                format: .cubeSingleLayout(layout: 2, faceSize: loaded.height),
                width: loaded.width, height: loaded.height, faceSize: loaded.height,
                is16Bit: loaded.is16Bit, colorSpace: loaded.colorSpace, rawData: loaded.rawData,
                metadata: loaded.metadata, properties: loaded.properties,
                faceMetadata: [], faceProperties: []
            )
        } else if loaded.height == 6 * loaded.width {
            return PanoramaSource(
                primaryURL: first, allSourceURLs: [first], directoryURL: dir, baseName: baseName,
                format: .cubeSingleLayout(layout: 3, faceSize: loaded.width),
                width: loaded.width, height: loaded.height, faceSize: loaded.width,
                is16Bit: loaded.is16Bit, colorSpace: loaded.colorSpace, rawData: loaded.rawData,
                metadata: loaded.metadata, properties: loaded.properties,
                faceMetadata: [], faceProperties: []
            )
        } else if loaded.width * 3 == loaded.height * 4 {
            let fSize = loaded.width / 4
            return PanoramaSource(
                primaryURL: first, allSourceURLs: [first], directoryURL: dir, baseName: baseName,
                format: .cubeSingleLayout(layout: 4, faceSize: fSize),
                width: loaded.width, height: loaded.height, faceSize: fSize,
                is16Bit: loaded.is16Bit, colorSpace: loaded.colorSpace, rawData: loaded.rawData,
                metadata: loaded.metadata, properties: loaded.properties,
                faceMetadata: [], faceProperties: []
            )
        } else if loaded.width * 4 == loaded.height * 3 {
            let fSize = loaded.width / 3
            return PanoramaSource(
                primaryURL: first, allSourceURLs: [first], directoryURL: dir, baseName: baseName,
                format: .cubeSingleLayout(layout: 5, faceSize: fSize),
                width: loaded.width, height: loaded.height, faceSize: fSize,
                is16Bit: loaded.is16Bit, colorSpace: loaded.colorSpace, rawData: loaded.rawData,
                metadata: loaded.metadata, properties: loaded.properties,
                faceMetadata: [], faceProperties: []
            )
        } else {
            return PanoramaSource(
                primaryURL: first, allSourceURLs: [first], directoryURL: dir, baseName: baseName,
                format: .equirectangular,
                width: loaded.width, height: loaded.height, faceSize: 0,
                is16Bit: loaded.is16Bit, colorSpace: loaded.colorSpace, rawData: loaded.rawData,
                metadata: loaded.metadata, properties: loaded.properties,
                faceMetadata: [], faceProperties: []
            )
        }
    }

    private static func imageDimensions(of url: URL) -> (width: Int, height: Int)? {
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, opts as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, opts as CFDictionary) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else {
            return nil
        }
        return (w, h)
    }

    // Detects 6 cubefaces in order: 0=Front, 1=Right, 2=Back, 3=Left, 4=Up, 5=Down
    static func detectSixCubefaces(from droppedFiles: [URL]) -> (faceURLs: [URL], baseName: String)? {
        guard let sample = droppedFiles.first,
              let sampleDims = imageDimensions(of: sample),
              sampleDims.width == sampleDims.height else { return nil }
        let dir = sample.deletingLastPathComponent()
        let stem = sample.deletingPathExtension().lastPathComponent

        let schemes: [(tokens: [String], separators: [String])] = [
            (["front", "right", "back", "left", "up", "down"], ["_", "-", "."]),
            (["front", "right", "back", "left", "top", "bottom"], ["_", "-", "."]),
            (["f", "r", "b", "l", "u", "d"], ["_", "-", "."]),
            (["0", "1", "2", "3", "4", "5"], ["_", "-", "."]),
            (["1", "2", "3", "4", "5", "6"], ["_", "-", "."])
        ]

        let candidateFiles: [URL]
        if droppedFiles.count >= 6 {
            candidateFiles = droppedFiles
        } else {
            let allInDir = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            candidateFiles = allInDir.filter {
                let ext = $0.pathExtension.lowercased()
                let s = $0.deletingPathExtension().lastPathComponent.lowercased()
                return ["jpg", "jpeg", "tif", "tiff"].contains(ext) && !s.hasSuffix("_edit")
            }
        }

        let lowerStem = stem.lowercased()
        for scheme in schemes {
            for sep in scheme.separators {
                for tok in scheme.tokens {
                    let suffix = sep + tok
                    if lowerStem.hasSuffix(suffix) {
                        let basePrefix = String(stem.dropLast(suffix.count))
                        var matched: [URL] = []
                        for neededTok in scheme.tokens {
                            let targetLower = (basePrefix + sep + neededTok).lowercased()
                            if let found = candidateFiles.first(where: { $0.deletingPathExtension().lastPathComponent.lowercased() == targetLower }) {
                                matched.append(found)
                            }
                        }
                        if matched.count == 6 {
                            let allMatchingSquares = matched.allSatisfy { faceURL in
                                guard let d = imageDimensions(of: faceURL) else { return false }
                                return d.width == sampleDims.width && d.height == sampleDims.height
                            }
                            if allMatchingSquares {
                                let cleanBase = basePrefix.isEmpty ? "cubemap" : basePrefix
                                return (matched, cleanBase)
                            }
                        }
                    }
                }
            }
        }
        return nil
    }

    private static func loadSixCubefaces(faceURLs: [URL], baseName: String) throws -> PanoramaSource {
        var faces: [LoadedImageBuffer] = []
        for url in faceURLs {
            faces.append(try loadSingleImage(url: url))
        }
        let faceSize = faces[0].width
        let is16 = faces.contains(where: { $0.is16Bit })
        for f in faces {
            if f.width != faceSize || f.height != faceSize {
                throw NSError(domain: "PanoViewExtractor", code: 2, userInfo: [NSLocalizedDescriptionKey: "All 6 cubeface images must be square and have identical dimensions."])
            }
        }

        let bytesPerPixel = is16 ? 8 : 4
        let faceBytes = faceSize * faceSize * bytesPerPixel
        var stacked = Data(capacity: faceBytes * 6)

        for f in faces {
            if f.is16Bit == is16 {
                stacked.append(f.rawData)
            } else {
                var promoted = Data(count: faceBytes)
                f.rawData.withUnsafeBytes { srcRaw in
                    promoted.withUnsafeMutableBytes { dstRaw in
                        let s = srcRaw.bindMemory(to: UInt8.self)
                        let d = dstRaw.bindMemory(to: UInt16.self)
                        for i in 0..<s.count {
                            d[i] = UInt16(s[i]) * 257
                        }
                    }
                }
                stacked.append(promoted)
            }
        }

        return PanoramaSource(
            primaryURL: faceURLs[0],
            allSourceURLs: faceURLs,
            directoryURL: faceURLs[0].deletingLastPathComponent(),
            baseName: baseName,
            format: .cubeSixFiles(faceURLs: faceURLs),
            width: faceSize,
            height: faceSize * 6,
            faceSize: faceSize,
            is16Bit: is16,
            colorSpace: faces[0].colorSpace,
            rawData: stacked,
            metadata: faces[0].metadata,
            properties: faces[0].properties,
            faceMetadata: faces.map { $0.metadata },
            faceProperties: faces.map { $0.properties }
        )
    }

    static func loadSingleImage(url: URL) throws -> LoadedImageBuffer {
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, sourceOpts as CFDictionary),
              let cgImage = CGImageSourceCreateImageAtIndex(src, 0, sourceOpts as CFDictionary) else {
            throw NSError(domain: "PanoViewExtractor", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not open file: \(url.lastPathComponent)"])
        }

        let width = cgImage.width
        let height = cgImage.height
        let is16Bit = cgImage.bitsPerComponent > 8
        let colorSpace = cgImage.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let metadata = CGImageSourceCopyMetadataAtIndex(src, 0, nil)
        let rawProps = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]

        let bytesPerComponent = is16Bit ? 2 : 1
        let bytesPerRow = width * 4 * bytesPerComponent
        let totalBytes = height * bytesPerRow
        var data = Data(count: totalBytes)

        let bitmapInfo: UInt32
        if is16Bit {
            bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
        } else {
            bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        }

        let drewOK = data.withUnsafeMutableBytes { ptr -> Bool in
            guard let baseAddress = ptr.baseAddress,
                  let ctx = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: is16Bit ? 16 : 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.interpolationQuality = .none
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }

        guard drewOK else {
            throw NSError(domain: "PanoViewExtractor", code: 4, userInfo: [NSLocalizedDescriptionKey: "Image buffer decoding error: \(url.lastPathComponent)"])
        }

        return LoadedImageBuffer(
            width: width,
            height: height,
            is16Bit: is16Bit,
            colorSpace: colorSpace,
            rawData: data,
            metadata: metadata,
            properties: rawProps
        )
    }

    static func writeLZW_TIFF(
        rawData: Data,
        width: Int,
        height: Int,
        is16Bit: Bool,
        colorSpace: CGColorSpace,
        metadata: CGImageMetadata?,
        properties: [CFString: Any]?,
        to url: URL
    ) throws {
        let bitsPerComponent = is16Bit ? 16 : 8
        let bitsPerPixel = bitsPerComponent * 4
        let bytesPerRow = width * 4 * (is16Bit ? 2 : 1)

        let bitmapInfo: UInt32
        if is16Bit {
            bitmapInfo = CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
        } else {
            bitmapInfo = CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        }

        guard let provider = CGDataProvider(data: rawData as CFData),
              let cgImage = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: bitsPerComponent,
                  bitsPerPixel: bitsPerPixel,
                  bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ) else {
            throw NSError(domain: "PanoViewExtractor", code: 5, userInfo: [NSLocalizedDescriptionKey: "Could not create CGImage for TIFF export."])
        }

        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.tiff.identifier as CFString, 1, nil) else {
            throw NSError(domain: "PanoViewExtractor", code: 6, userInfo: [NSLocalizedDescriptionKey: "Could not create output file: \(url.lastPathComponent)"])
        }

        var destProps: [CFString: Any] = [:]
        if let props = properties {
            for (k, v) in props {
                if k == kCGImagePropertyOrientation { continue }
                destProps[k] = v
            }
        }
        destProps[kCGImagePropertyOrientation] = 1

        var tiffDict = (destProps[kCGImagePropertyTIFFDictionary] as? [CFString: Any]) ?? [:]
        tiffDict[kCGImagePropertyTIFFCompression] = 5 // LZW lossless compression
        tiffDict[kCGImagePropertyTIFFOrientation] = 1
        destProps[kCGImagePropertyTIFFDictionary] = tiffDict

        if let meta = metadata {
            let mutableMeta = CGImageMetadataCreateMutableCopy(meta) ?? CGImageMetadataCreateMutable()
            CGImageDestinationAddImageAndMetadata(dest, cgImage, mutableMeta, destProps as CFDictionary)
        } else {
            CGImageDestinationAddImage(dest, cgImage, destProps as CFDictionary)
        }

        if !CGImageDestinationFinalize(dest) {
            throw NSError(domain: "PanoViewExtractor", code: 7, userInfo: [NSLocalizedDescriptionKey: "Error writing TIFF file: \(url.lastPathComponent)"])
        }
    }
}
