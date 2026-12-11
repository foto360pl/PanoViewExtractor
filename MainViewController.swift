import Cocoa
import MetalKit
import UniformTypeIdentifiers

final class HoverLinkButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private let normalColor = NSColor(calibratedRed: 0.62, green: 0.62, blue: 0.68, alpha: 1.0)
    private let hoverColor = NSColor(calibratedWhite: 1.0, alpha: 1.0)

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .cursorUpdate],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.pointingHand.set()
    }

    override func mouseEntered(with event: NSEvent) {
        NSCursor.pointingHand.set()
        applyColor(hoverColor)
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
        applyColor(normalColor)
    }

    func applyColor(_ color: NSColor) {
        attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .regular),
                .foregroundColor: color
            ]
        )
    }
}

final class HoverActionButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private let normalBg = NSColor(calibratedRed: 0.17, green: 0.17, blue: 0.20, alpha: 1.0).cgColor
    private let hoverBg = NSColor(calibratedRed: 0.22, green: 0.22, blue: 0.26, alpha: 1.0).cgColor

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        if isEnabled {
            layer?.backgroundColor = hoverBg
        }
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = normalBg
    }
}

final class ActionPillButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private var isHovered: Bool = false

    override var isEnabled: Bool {
        didSet { updateAppearance() }
    }

    override var title: String {
        didSet { updateAppearance() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        translatesAutoresizingMaskIntoConstraints = false
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 7.0
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1.0
        updateAppearance()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateAppearance()
    }

    override func draw(_ dirtyRect: NSRect) {
        let titleSize = attributedTitle.size()
        let x = (bounds.width - titleSize.width) * 0.5
        let shift: CGFloat = isFlipped ? 0.5 : -0.5
        let y = (bounds.height - titleSize.height) * 0.5 + shift
        attributedTitle.draw(at: NSPoint(x: round(x), y: y))
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        layer?.backgroundColor = NSColor(calibratedRed: 0.14, green: 0.14, blue: 0.17, alpha: 1.0).cgColor
        super.mouseDown(with: event)
        updateAppearance()
    }

    func updateAppearance() {
        let bgColor: NSColor
        let borderColor: NSColor
        let textColor: NSColor

        if !isEnabled {
            bgColor = NSColor(calibratedRed: 0.145, green: 0.145, blue: 0.172, alpha: 1.0)
            borderColor = NSColor(calibratedWhite: 1.0, alpha: 0.07)
            textColor = NSColor(calibratedWhite: 1.0, alpha: 0.28)
        } else if isHovered {
            bgColor = NSColor(calibratedRed: 0.24, green: 0.24, blue: 0.28, alpha: 1.0)
            borderColor = NSColor(calibratedWhite: 1.0, alpha: 0.20)
            textColor = NSColor(calibratedWhite: 0.96, alpha: 1.0)
        } else {
            bgColor = NSColor(calibratedRed: 0.19, green: 0.19, blue: 0.225, alpha: 1.0)
            borderColor = NSColor(calibratedWhite: 1.0, alpha: 0.14)
            textColor = NSColor(calibratedWhite: 0.92, alpha: 1.0)
        }

        layer?.backgroundColor = bgColor.cgColor
        layer?.borderColor = borderColor.cgColor
        attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 16.0, weight: .medium),
                .foregroundColor: textColor
            ]
        )
    }
}

final class DropzoneIllustrationView: NSView {
    private let iconImage: NSImage? = {
        if let url = Bundle.main.url(forResource: "DropzoneIcon", withExtension: "png") {
            return NSImage(contentsOf: url)
        }
        return nil
    }()

    var aspectRatio: CGFloat {
        guard let img = iconImage, img.size.height > 0 else { return 1.0 }
        return img.size.width / img.size.height
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let img = iconImage, let ctx = NSGraphicsContext.current {
            ctx.imageInterpolation = .high
            img.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1.0)
            return
        }
        drawPanoramaToCubeIllustration(in: bounds)
    }

    private func drawPanoramaToCubeIllustration(in rect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        let w = rect.width
        let h = rect.height
        let ox = rect.minX
        let oy = rect.minY
        func pt(_ nx: CGFloat, _ ny: CGFloat) -> CGPoint {
            return CGPoint(x: ox + nx * w, y: oy + ny * h)
        }
        let strokeW = max(1.8, w * 0.022)
        let darkStroke = NSColor(calibratedRed: 0.06, green: 0.06, blue: 0.08, alpha: 1.0).cgColor
        ctx.saveGState()
        NSColor(calibratedWhite: 0.0, alpha: 0.40).setFill()
        NSBezierPath(ovalIn: NSRect(x: ox + 0.06 * w, y: oy + 0.05 * h, width: 0.45 * w, height: 0.08 * h)).fill()
        NSBezierPath(ovalIn: NSRect(x: ox + 0.60 * w, y: oy + 0.03 * h, width: 0.34 * w, height: 0.08 * h)).fill()
        ctx.restoreGState()
        let panoPath = CGMutablePath()
        panoPath.move(to: pt(0.04, 0.62))
        panoPath.addQuadCurve(to: pt(0.52, 0.62), control: pt(0.28, 0.54))
        panoPath.addLine(to: pt(0.52, 0.17))
        panoPath.addQuadCurve(to: pt(0.04, 0.17), control: pt(0.28, 0.10))
        panoPath.closeSubpath()
        ctx.saveGState()
        ctx.addPath(panoPath)
        ctx.clip()
        let skyColors = [
            NSColor(calibratedRed: 0.22, green: 0.67, blue: 0.99, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 0.72, green: 0.90, blue: 1.00, alpha: 1.0).cgColor
        ] as CFArray
        if let skyGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: skyColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(skyGrad, start: pt(0.28, 0.62), end: pt(0.28, 0.14), options: [])
        }
        let sunR = w * 0.072
        let sunCenter = pt(0.18, 0.45)
        ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.02, alpha: 1.0).cgColor)
        ctx.fillEllipse(in: CGRect(x: sunCenter.x - sunR, y: sunCenter.y - sunR, width: sunR * 2, height: sunR * 2))
        let hill2 = CGMutablePath()
        hill2.move(to: pt(0.22, 0.10))
        hill2.addCurve(to: pt(0.38, 0.44), control1: pt(0.28, 0.22), control2: pt(0.33, 0.44))
        hill2.addCurve(to: pt(0.54, 0.20), control1: pt(0.43, 0.44), control2: pt(0.48, 0.28))
        hill2.addLine(to: pt(0.54, 0.10))
        hill2.closeSubpath()
        ctx.setFillColor(NSColor(calibratedRed: 0.15, green: 0.60, blue: 0.22, alpha: 1.0).cgColor)
        ctx.addPath(hill2)
        ctx.fillPath()
        let hill1 = CGMutablePath()
        hill1.move(to: pt(0.02, 0.22))
        hill1.addCurve(to: pt(0.20, 0.36), control1: pt(0.09, 0.26), control2: pt(0.14, 0.36))
        hill1.addCurve(to: pt(0.46, 0.12), control1: pt(0.27, 0.36), control2: pt(0.36, 0.18))
        hill1.addLine(to: pt(0.02, 0.10))
        hill1.closeSubpath()
        ctx.setFillColor(NSColor(calibratedRed: 0.25, green: 0.76, blue: 0.32, alpha: 1.0).cgColor)
        ctx.addPath(hill1)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(panoPath)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(strokeW)
        ctx.setStrokeColor(darkStroke)
        ctx.strokePath()
        ctx.restoreGState()
        let arrowPath = CGMutablePath()
        arrowPath.move(to: pt(0.28, 0.67))
        arrowPath.addQuadCurve(to: pt(0.60, 0.81), control: pt(0.44, 0.95))
        arrowPath.addLine(to: pt(0.61, 0.88))
        arrowPath.addLine(to: pt(0.70, 0.73))
        arrowPath.addLine(to: pt(0.56, 0.66))
        arrowPath.addLine(to: pt(0.58, 0.72))
        arrowPath.addQuadCurve(to: pt(0.28, 0.67), control: pt(0.43, 0.83))
        arrowPath.closeSubpath()
        ctx.saveGState()
        ctx.addPath(arrowPath)
        ctx.setFillColor(NSColor(calibratedRed: 0.94, green: 0.95, blue: 0.97, alpha: 1.0).cgColor)
        ctx.fillPath()
        ctx.addPath(arrowPath)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(strokeW * 0.88)
        ctx.setStrokeColor(darkStroke)
        ctx.strokePath()
        ctx.restoreGState()
        let pCenter = pt(0.77, 0.43)
        let pTop    = pt(0.77, 0.65)
        let pTopR   = pt(0.95, 0.54)
        let pBotR   = pt(0.95, 0.22)
        let pBot    = pt(0.77, 0.10)
        let pBotL   = pt(0.59, 0.22)
        let pTopL   = pt(0.59, 0.54)
        let cubeOuter = CGMutablePath()
        cubeOuter.move(to: pTop)
        cubeOuter.addLine(to: pTopR)
        cubeOuter.addLine(to: pBotR)
        cubeOuter.addLine(to: pBot)
        cubeOuter.addLine(to: pBotL)
        cubeOuter.addLine(to: pTopL)
        cubeOuter.closeSubpath()
        let topFace = CGMutablePath()
        topFace.move(to: pTop)
        topFace.addLine(to: pTopR)
        topFace.addLine(to: pCenter)
        topFace.addLine(to: pTopL)
        topFace.closeSubpath()
        ctx.saveGState()
        ctx.addPath(topFace)
        ctx.clip()
        let topSky = [
            NSColor(calibratedRed: 0.30, green: 0.72, blue: 1.00, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 0.74, green: 0.91, blue: 1.00, alpha: 1.0).cgColor
        ] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: topSky, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(g, start: pTop, end: pCenter, options: [])
        }
        let sunCubeCenter = pt(0.77, 0.54)
        ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.02, alpha: 1.0).cgColor)
        ctx.fillEllipse(in: CGRect(x: sunCubeCenter.x - w * 0.068, y: sunCubeCenter.y - h * 0.036, width: w * 0.136, height: h * 0.072))
        ctx.restoreGState()
        let leftFace = CGMutablePath()
        leftFace.move(to: pTopL)
        leftFace.addLine(to: pCenter)
        leftFace.addLine(to: pBot)
        leftFace.addLine(to: pBotL)
        leftFace.closeSubpath()
        ctx.saveGState()
        ctx.addPath(leftFace)
        ctx.clip()
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: skyColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(g, start: pTopL, end: pBotL, options: [])
        }
        let leftHill = CGMutablePath()
        leftHill.move(to: pt(0.58, 0.25))
        leftHill.addQuadCurve(to: pt(0.78, 0.23), control: pt(0.68, 0.38))
        leftHill.addLine(to: pt(0.78, 0.09))
        leftHill.addLine(to: pt(0.58, 0.18))
        leftHill.closeSubpath()
        ctx.setFillColor(NSColor(calibratedRed: 0.24, green: 0.75, blue: 0.31, alpha: 1.0).cgColor)
        ctx.addPath(leftHill)
        ctx.fillPath()
        ctx.restoreGState()
        let rightFace = CGMutablePath()
        rightFace.move(to: pCenter)
        rightFace.addLine(to: pTopR)
        rightFace.addLine(to: pBotR)
        rightFace.addLine(to: pBot)
        rightFace.closeSubpath()
        ctx.saveGState()
        ctx.addPath(rightFace)
        ctx.clip()
        let rightSky = [
            NSColor(calibratedRed: 0.20, green: 0.61, blue: 0.93, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 0.64, green: 0.85, blue: 0.97, alpha: 1.0).cgColor
        ] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: rightSky, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(g, start: pTopR, end: pBotR, options: [])
        }
        let rightHill = CGMutablePath()
        rightHill.move(to: pt(0.76, 0.23))
        rightHill.addQuadCurve(to: pt(0.96, 0.27), control: pt(0.87, 0.42))
        rightHill.addLine(to: pt(0.96, 0.18))
        rightHill.addLine(to: pt(0.76, 0.09))
        rightHill.closeSubpath()
        ctx.setFillColor(NSColor(calibratedRed: 0.18, green: 0.66, blue: 0.25, alpha: 1.0).cgColor)
        ctx.addPath(rightHill)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(cubeOuter)
        ctx.move(to: pCenter)
        ctx.addLine(to: pTopL)
        ctx.move(to: pCenter)
        ctx.addLine(to: pTopR)
        ctx.move(to: pCenter)
        ctx.addLine(to: pBot)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.setLineWidth(strokeW)
        ctx.setStrokeColor(darkStroke)
        ctx.strokePath()
        ctx.restoreGState()
        ctx.restoreGState()
    }
}

final class HatchedDropOverlayView: NSView {
    var onFilesDropped: (([URL]) -> Void)?
    var isInteractionLocked: Bool = false

    var isDragTargeted: Bool = false {
        didSet {
            if oldValue != isDragTargeted {
                needsDisplay = true
            }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isInteractionLocked else { return [] }
        isDragTargeted = true
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDragTargeted = false
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        isDragTargeted = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDragTargeted = false
        guard !isInteractionLocked else { return false }
        guard let items = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL], !items.isEmpty else {
            return false
        }
        onFilesDropped?(items)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let lineWidth: CGFloat = isDragTargeted ? 1.8 : 1.2
        let insetRect = bounds.insetBy(dx: lineWidth * 0.5, dy: lineWidth * 0.5)
        let roundedPath = CGPath(roundedRect: insetRect, cornerWidth: 14, cornerHeight: 14, transform: nil)

        ctx.saveGState()
        ctx.addPath(roundedPath)
        ctx.clip()

        let fillColor = isDragTargeted
            ? NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.22, alpha: 1.0)
            : NSColor(calibratedRed: 0.122, green: 0.122, blue: 0.142, alpha: 1.0)
        ctx.setFillColor(fillColor.cgColor)
        ctx.fill(bounds)

        ctx.setStrokeColor(NSColor(calibratedWhite: 1.0, alpha: 0.025).cgColor)
        ctx.setLineWidth(1.0)
        let step: CGFloat = 11.0
        let span = bounds.width + bounds.height
        var offset: CGFloat = -bounds.height
        while offset < span {
            ctx.move(to: CGPoint(x: offset, y: 0))
            ctx.addLine(to: CGPoint(x: offset + bounds.height, y: bounds.height))
            offset += step
        }
        ctx.strokePath()

        let glowAlpha: CGFloat = isDragTargeted ? 0.28 : 0.08
        let glowColors = [
            NSColor(calibratedRed: 0.34, green: 0.42, blue: 0.96, alpha: glowAlpha).cgColor,
            NSColor(calibratedRed: 0.34, green: 0.42, blue: 0.96, alpha: 0.0).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glowColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: bounds.midX, y: 0),
                end: CGPoint(x: bounds.midX, y: bounds.height * 0.45),
                options: []
            )
        }

        ctx.restoreGState()

        ctx.saveGState()
        let strokeColor = isDragTargeted
            ? NSColor(calibratedRed: 0.42, green: 0.52, blue: 1.0, alpha: 0.95)
            : NSColor(calibratedWhite: 1.0, alpha: 0.16)
        ctx.setStrokeColor(strokeColor.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineDash(phase: 0, lengths: [6.0, 5.0])
        ctx.addPath(roundedPath)
        ctx.strokePath()
        ctx.restoreGState()
    }
}

final class PanoramaMTKView: MTKView {
    var onFilesDropped: (([URL]) -> Void)?
    var onDragBegan: (() -> Void)?
    var onCameraChanged: ((Float, Float, Float) -> Void)? // deltaYaw, deltaPitch, deltaFov
    var hasLoadedPanorama: Bool = false
    var isInteractionLocked: Bool = false

    private var lastMousePoint: NSPoint?
    private var zoomTimer: Timer?
    private var activeZoomDirection: Float = 0.0 // -1 = zoom in (Shift), +1 = zoom out (Cmd)

    override init(frame frameRect: NSRect, device: MTLDevice?) {
        super.init(frame: frameRect, device: device)
        registerForDraggedTypes([.fileURL])
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func resignFirstResponder() -> Bool {
        stopZoomTimer()
        return super.resignFirstResponder()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isInteractionLocked else { return [] }
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard !isInteractionLocked else { return false }
        guard let items = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL], !items.isEmpty else {
            return false
        }
        onFilesDropped?(items)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard hasLoadedPanorama, !isInteractionLocked else { return }
        lastMousePoint = convert(event.locationInWindow, from: nil)
        onDragBegan?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard hasLoadedPanorama, !isInteractionLocked, let prev = lastMousePoint else { return }
        let curr = convert(event.locationInWindow, from: nil)
        let dx = Float(curr.x - prev.x)
        let dy = Float(curr.y - prev.y)
        lastMousePoint = curr
        onCameraChanged?(-dx, dy, 0.0)
    }

    override func mouseUp(with event: NSEvent) {
        lastMousePoint = nil
    }

    override func scrollWheel(with event: NSEvent) {
        guard hasLoadedPanorama, !isInteractionLocked else { return }
        let dy = Float(event.scrollingDeltaY)
        if abs(dy) > 0.001 {
            let factor: Float = event.hasPreciseScrollingDeltas ? 0.14 : 1.6
            onCameraChanged?(0.0, 0.0, -dy * factor)
        }
    }

    override func flagsChanged(with event: NSEvent) {
        guard hasLoadedPanorama, !isInteractionLocked else {
            stopZoomTimer()
            return
        }
        let mods = event.modifierFlags.intersection([.shift, .command, .option, .control])
        if mods == .shift {
            startZoomTimer(direction: -1.0) // Shift -> zoom in (smaller FoV)
        } else if mods == .command {
            startZoomTimer(direction: 1.0)  // Cmd -> zoom out (larger FoV)
        } else {
            stopZoomTimer()
        }
    }

    private func startZoomTimer(direction: Float) {
        if activeZoomDirection == direction, zoomTimer != nil { return }
        stopZoomTimer()
        activeZoomDirection = direction
        zoomTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self = self, self.hasLoadedPanorama, !self.isInteractionLocked else { return }
            self.onCameraChanged?(0.0, 0.0, self.activeZoomDirection * 0.65)
        }
    }

    func stopZoomTimer() {
        zoomTimer?.invalidate()
        zoomTimer = nil
        activeZoomDirection = 0.0
    }
}

final class MainViewController: NSViewController, MTKViewDelegate, NSTextFieldDelegate {

    private var engine: PanoramaEngine!
    private var mtkView: PanoramaMTKView!
    private var camera = CameraState()
    private var rawDragPitch: Float = 0.0
    private var isTransitioning: Bool = false
    private var statusRevertWorkItem: DispatchWorkItem?
    private let fadeDuration: TimeInterval = 0.5

    // Top parameter controls
    private let newFileButton = NSButton(title: "New File", target: nil, action: nil)
    private let yawField = NSTextField()
    private let pitchField = NSTextField()
    private let fovField = NSTextField()
    private let resetViewButton = NSButton(title: "Reset", target: nil, action: nil)

    // Sibling viewport stack: dropOverlayView (bottom) -> mtkView (middle) -> transitionSnapshotView (top)
    private let dropOverlayView = HatchedDropOverlayView()
    private let illustrationView = DropzoneIllustrationView()
    private let dropTitleLabel = NSTextField(labelWithString: "EXTRACT & PATCH\n360° PANORAMA VIEW")
    private let dropSubLabel = NSTextField(labelWithString: "Drop spherical, cubical images here\nto extract and patch views")
    private let selectFilesButton = HoverActionButton(title: "Select files", target: nil, action: nil)
    private let transitionSnapshotView = NSImageView()

    // Bottom actions & status pill
    private let exportButton = ActionPillButton(title: "EXPORT", target: nil, action: nil)
    private let importButton = ActionPillButton(title: "IMPORT", target: nil, action: nil)
    private let statusPillView = NSView()
    private let statusLabel = NSTextField(labelWithString: "Ready - drop a 360° panorama")

    private let normalStatusTextColor = NSColor(calibratedWhite: 0.92, alpha: 1.0)
    private let errorStatusTextColor = NSColor(calibratedRed: 0.98, green: 0.52, blue: 0.48, alpha: 1.0)

    var hasLoadedPanoramas: Bool {
        guard let engine = engine else { return false }
        if isTransitioning && !engine.hasNextBatchItem && engine.exportedPatches.isEmpty {
            return false
        }
        return (mtkView?.hasLoadedPanorama ?? false) || engine.source != nil || !engine.batchQueue.isEmpty
    }

    var unimportedPatchesCount: Int {
        return engine?.exportedPatches.count ?? 0
    }

    override func loadView() {
        // Default 620x620 viewport -> 660x810 content size
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 660, height: 813))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(calibratedRed: 0.095, green: 0.095, blue: 0.110, alpha: 1.0).cgColor
        self.view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        do {
            engine = try PanoramaEngine()
        } catch {
            showAlert(title: "Metal Initialization Error", message: error.localizedDescription)
            return
        }

        setupUI()
        rawDragPitch = camera.pitch
        syncFieldsFromCamera()
        updateButtonsState()
    }

    private func setupUI() {
        let margin: CGFloat = 20.0

        // 1. Top parameter bar: [New File] <--- centered [Yaw | Pitch | FoV] ---> [Reset]
        let topBar = NSView()
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        newFileButton.translatesAutoresizingMaskIntoConstraints = false
        newFileButton.bezelStyle = .rounded
        newFileButton.controlSize = .regular
        newFileButton.font = NSFont.systemFont(ofSize: 12.0, weight: .medium)
        newFileButton.target = self
        newFileButton.action = #selector(newFileClicked)

        let yawGroup = makeParamControl(title: "Yaw:", field: yawField, tag: 1)
        let pitchGroup = makeParamControl(title: "Pitch:", field: pitchField, tag: 2)
        let fovGroup = makeParamControl(title: "FoV:", field: fovField, tag: 4)

        let paramStack = NSStackView(views: [yawGroup, pitchGroup, fovGroup])
        paramStack.translatesAutoresizingMaskIntoConstraints = false
        paramStack.orientation = .horizontal
        paramStack.spacing = 12
        paramStack.alignment = .centerY

        resetViewButton.translatesAutoresizingMaskIntoConstraints = false
        resetViewButton.bezelStyle = .rounded
        resetViewButton.controlSize = .regular
        resetViewButton.font = NSFont.systemFont(ofSize: 12.0, weight: .medium)
        resetViewButton.target = self
        resetViewButton.action = #selector(resetViewClicked)

        topBar.addSubview(newFileButton)
        topBar.addSubview(paramStack)
        topBar.addSubview(resetViewButton)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.topAnchor, constant: 14),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            topBar.heightAnchor.constraint(equalToConstant: 26),

            newFileButton.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
            newFileButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            paramStack.centerXAnchor.constraint(equalTo: topBar.centerXAnchor),
            paramStack.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            resetViewButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
            resetViewButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor)
        ])

        // 2A. Bottom layer of 1:1 viewport: Empty dropzone overlay
        dropOverlayView.translatesAutoresizingMaskIntoConstraints = false
        dropOverlayView.wantsLayer = true
        dropOverlayView.onFilesDropped = { [weak self] urls in
            self?.handleOpenFiles(urls)
        }
        view.addSubview(dropOverlayView)

        let centerGroup = NSView()
        centerGroup.translatesAutoresizingMaskIntoConstraints = false
        dropOverlayView.addSubview(centerGroup)

        illustrationView.translatesAutoresizingMaskIntoConstraints = false
        illustrationView.wantsLayer = true

        // Heading: 20.0 pt
        dropTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        dropTitleLabel.font = NSFont.systemFont(ofSize: 20.0, weight: .semibold)
        dropTitleLabel.textColor = NSColor(calibratedWhite: 0.96, alpha: 1.0)
        dropTitleLabel.alignment = .center
        dropTitleLabel.maximumNumberOfLines = 2

        // Subtitle: 15.0 pt, without "here"
        dropSubLabel.translatesAutoresizingMaskIntoConstraints = false
        dropSubLabel.font = NSFont.systemFont(ofSize: 15.0, weight: .regular)
        dropSubLabel.textColor = NSColor(calibratedRed: 0.62, green: 0.62, blue: 0.68, alpha: 1.0)
        dropSubLabel.alignment = .center
        dropSubLabel.maximumNumberOfLines = 2

        selectFilesButton.translatesAutoresizingMaskIntoConstraints = false
        selectFilesButton.isBordered = false
        selectFilesButton.wantsLayer = true
        selectFilesButton.layer?.backgroundColor = NSColor(calibratedRed: 0.17, green: 0.17, blue: 0.20, alpha: 1.0).cgColor
        selectFilesButton.layer?.cornerRadius = 7
        selectFilesButton.layer?.borderWidth = 1.0
        selectFilesButton.layer?.borderColor = NSColor(calibratedWhite: 1.0, alpha: 0.14).cgColor
        selectFilesButton.attributedTitle = NSAttributedString(
            string: "Select files",
            attributes: [
                .font: NSFont.systemFont(ofSize: 13.0, weight: .medium),
                .foregroundColor: NSColor(calibratedWhite: 0.90, alpha: 1.0)
            ]
        )
        selectFilesButton.target = self
        selectFilesButton.action = #selector(openFileDialog)

        centerGroup.addSubview(illustrationView)
        centerGroup.addSubview(dropTitleLabel)
        centerGroup.addSubview(dropSubLabel)
        centerGroup.addSubview(selectFilesButton)

        // 2B. Middle layer of 1:1 viewport: Metal panorama view
        mtkView = PanoramaMTKView(frame: .zero, device: engine.device)
        mtkView.translatesAutoresizingMaskIntoConstraints = false
        mtkView.delegate = self
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.framebufferOnly = false
        mtkView.clearColor = MTLClearColor(red: 0.095, green: 0.095, blue: 0.110, alpha: 1.0)
        mtkView.isPaused = true
        mtkView.enableSetNeedsDisplay = true
        mtkView.wantsLayer = true
        mtkView.layer?.cornerRadius = 14
        mtkView.layer?.masksToBounds = true
        mtkView.layer?.isOpaque = false
        mtkView.isHidden = true
        mtkView.alphaValue = 1.0
        view.addSubview(mtkView)

        mtkView.onFilesDropped = { [weak self] urls in
            guard let self = self, !self.isTransitioning else { return }
            if self.hasLoadedPanoramas {
                do {
                    let prevStatus = self.statusLabel.stringValue
                    let addedCount = try self.engine.appendToBatch(from: urls)
                    self.updateButtonsState()
                    let noun = addedCount == 1 ? "panorama" : "panoramas"
                    let newTotal = self.engine.batchQueue.count
                    let currentPos = self.engine.currentBatchIndex + 1
                    self.statusLabel.stringValue = "Added \(addedCount) \(noun) to queue (\(currentPos)/\(newTotal))"

                    self.statusRevertWorkItem?.cancel()
                    let workItem = DispatchWorkItem { [weak self] in
                        guard let self = self, self.hasLoadedPanoramas else { return }
                        var restored = prevStatus
                        if let range = restored.range(of: #"\(\d+/\d+\)"#, options: .regularExpression) {
                            restored.replaceSubrange(range, with: "(\(self.engine.currentBatchIndex + 1)/\(self.engine.batchQueue.count))")
                        } else if self.engine.batchQueue.count > 1 {
                            restored = "\(restored) (\(self.engine.currentBatchIndex + 1)/\(self.engine.batchQueue.count))"
                        }
                        self.statusLabel.stringValue = restored
                    }
                    self.statusRevertWorkItem = workItem
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: workItem)
                } catch {
                    self.showAlert(title: "Invalid Files", message: error.localizedDescription)
                }
            } else {
                self.handleOpenFiles(urls)
            }
        }
        mtkView.onDragBegan = { [weak self] in
            guard let self = self else { return }
            self.rawDragPitch = self.camera.pitch
        }
        mtkView.onCameraChanged = { [weak self] dYaw, dPitch, dFov in
            guard let self = self else { return }
            let viewWidth = max(1.0, Float(self.mtkView.bounds.width))
            let degPerPx = self.camera.fov / viewWidth
            self.camera.yaw = self.wrapAngle(self.camera.yaw + dYaw * degPerPx)
            if abs(dPitch) > 0.0001 {
                self.rawDragPitch = max(-90.0, min(90.0, self.rawDragPitch - dPitch * degPerPx))
                self.camera.pitch = self.applyStickyPitch(self.rawDragPitch)
            }
            self.camera.fov = max(15.0, min(120.0, self.camera.fov + dFov))
            self.syncFieldsFromCamera()
            self.mtkView.setNeedsDisplay(self.mtkView.bounds)
        }

        // 2C. Top layer of 1:1 viewport: Offscreen Metal snapshot for crossfade between batch items
        transitionSnapshotView.translatesAutoresizingMaskIntoConstraints = false
        transitionSnapshotView.imageScaling = .scaleAxesIndependently
        transitionSnapshotView.wantsLayer = true
        transitionSnapshotView.layer?.cornerRadius = 14
        transitionSnapshotView.layer?.masksToBounds = true
        transitionSnapshotView.isHidden = true
        transitionSnapshotView.alphaValue = 0.0
        view.addSubview(transitionSnapshotView)

        NSLayoutConstraint.activate([
            dropOverlayView.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 12),
            dropOverlayView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            dropOverlayView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            dropOverlayView.heightAnchor.constraint(equalTo: dropOverlayView.widthAnchor, multiplier: 1.0),

            mtkView.topAnchor.constraint(equalTo: dropOverlayView.topAnchor),
            mtkView.leadingAnchor.constraint(equalTo: dropOverlayView.leadingAnchor),
            mtkView.trailingAnchor.constraint(equalTo: dropOverlayView.trailingAnchor),
            mtkView.bottomAnchor.constraint(equalTo: dropOverlayView.bottomAnchor),

            transitionSnapshotView.topAnchor.constraint(equalTo: dropOverlayView.topAnchor),
            transitionSnapshotView.leadingAnchor.constraint(equalTo: dropOverlayView.leadingAnchor),
            transitionSnapshotView.trailingAnchor.constraint(equalTo: dropOverlayView.trailingAnchor),
            transitionSnapshotView.bottomAnchor.constraint(equalTo: dropOverlayView.bottomAnchor),

            centerGroup.centerXAnchor.constraint(equalTo: dropOverlayView.centerXAnchor),
            centerGroup.centerYAnchor.constraint(equalTo: dropOverlayView.centerYAnchor),
            centerGroup.widthAnchor.constraint(lessThanOrEqualTo: dropOverlayView.widthAnchor, constant: -32),

            illustrationView.topAnchor.constraint(equalTo: centerGroup.topAnchor),
            illustrationView.centerXAnchor.constraint(equalTo: centerGroup.centerXAnchor),
            illustrationView.heightAnchor.constraint(equalToConstant: 170.0),
            illustrationView.widthAnchor.constraint(equalTo: illustrationView.heightAnchor, multiplier: illustrationView.aspectRatio),

            dropTitleLabel.topAnchor.constraint(equalTo: illustrationView.bottomAnchor, constant: 22.0),
            dropTitleLabel.leadingAnchor.constraint(equalTo: centerGroup.leadingAnchor),
            dropTitleLabel.trailingAnchor.constraint(equalTo: centerGroup.trailingAnchor),

            dropSubLabel.topAnchor.constraint(equalTo: dropTitleLabel.bottomAnchor, constant: 10),
            dropSubLabel.leadingAnchor.constraint(equalTo: centerGroup.leadingAnchor),
            dropSubLabel.trailingAnchor.constraint(equalTo: centerGroup.trailingAnchor),

            selectFilesButton.topAnchor.constraint(equalTo: dropSubLabel.bottomAnchor, constant: 24),
            selectFilesButton.centerXAnchor.constraint(equalTo: centerGroup.centerXAnchor),
            selectFilesButton.widthAnchor.constraint(equalToConstant: 132),
            selectFilesButton.heightAnchor.constraint(equalToConstant: 34),
            selectFilesButton.bottomAnchor.constraint(equalTo: centerGroup.bottomAnchor)
        ])

        // 3. Action buttons (EXPORT / IMPORT — 16.0 pt font, 38 pt height)
        styleActionButton(exportButton)
        exportButton.target = self
        exportButton.action = #selector(exportClicked)

        styleActionButton(importButton)
        importButton.target = self
        importButton.action = #selector(importClicked)

        let buttonStack = NSStackView(views: [exportButton, importButton])
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        buttonStack.orientation = .horizontal
        exportButton.heightAnchor.constraint(equalTo: buttonStack.heightAnchor).isActive = true
        importButton.heightAnchor.constraint(equalTo: buttonStack.heightAnchor).isActive = true
        buttonStack.distribution = .fillEqually
        buttonStack.spacing = 12
        view.addSubview(buttonStack)

        // 4. Status pill (cornerRadius 6.0 pt continuous, border lineWidth = 1.0 pt)
        statusPillView.translatesAutoresizingMaskIntoConstraints = false
        statusPillView.wantsLayer = true
        statusPillView.layer?.backgroundColor = NSColor(calibratedRed: 0.16, green: 0.16, blue: 0.19, alpha: 1.0).cgColor
        statusPillView.layer?.cornerRadius = 7.0
        statusPillView.layer?.cornerCurve = .continuous
        statusPillView.layer?.borderWidth = 1.0
        statusPillView.layer?.borderColor = NSColor(calibratedWhite: 1.0, alpha: 0.10).cgColor
        view.addSubview(statusPillView)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        statusLabel.textColor = normalStatusTextColor
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusPillView.addSubview(statusLabel)

        // 5. Divider line + footer
        let separator = NSView()
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 0.10).cgColor
        view.addSubview(separator)

        let footerTextColor = NSColor(calibratedRed: 0.62, green: 0.62, blue: 0.68, alpha: 1.0)

        let leftFooterLabel = NSTextField(labelWithString: "© FOTO360")
        leftFooterLabel.translatesAutoresizingMaskIntoConstraints = false
        leftFooterLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .regular)
        leftFooterLabel.textColor = footerTextColor
        view.addSubview(leftFooterLabel)

        let rightFooterButton = HoverLinkButton(title: "foto360.pl", target: self, action: #selector(openFoto360Website))
        rightFooterButton.translatesAutoresizingMaskIntoConstraints = false
        rightFooterButton.isBordered = false
        rightFooterButton.applyColor(footerTextColor)
        view.addSubview(rightFooterButton)

        NSLayoutConstraint.activate([
            buttonStack.topAnchor.constraint(equalTo: dropOverlayView.bottomAnchor, constant: 14),
            buttonStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            buttonStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            buttonStack.heightAnchor.constraint(equalToConstant: 41),

            statusPillView.topAnchor.constraint(equalTo: buttonStack.bottomAnchor, constant: 10),
            statusPillView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            statusPillView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            statusPillView.heightAnchor.constraint(equalToConstant: 26),

            statusLabel.leadingAnchor.constraint(equalTo: statusPillView.leadingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: statusPillView.trailingAnchor, constant: -12),
            statusLabel.centerYAnchor.constraint(equalTo: statusPillView.centerYAnchor),

            separator.topAnchor.constraint(equalTo: statusPillView.bottomAnchor, constant: 12),
            separator.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            separator.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            separator.heightAnchor.constraint(equalToConstant: 1.0),

            leftFooterLabel.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 10),
            leftFooterLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            leftFooterLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12),

            rightFooterButton.centerYAnchor.constraint(equalTo: leftFooterLabel.centerYAnchor),
            rightFooterButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin)
        ])
    }

    private func setStatus(_ text: String, isError: Bool = false) {
        statusLabel.stringValue = text
        statusLabel.textColor = isError ? errorStatusTextColor : normalStatusTextColor
    }

    private func formatLoadedStatus(for src: PanoramaSource) -> String {
        let depthStr = src.is16Bit ? "16-bit" : "8-bit"
        let typeStr: String
        switch src.format {
        case .equirectangular:
            typeStr = "Equirectangular \(src.width)x\(src.height)"
        case .cubeSixFiles:
            typeStr = "Cubefaces (6x \(src.faceSize)x\(src.faceSize))"
        case .cubeSingleLayout(_, let f):
            typeStr = "Cubemap (\(f)x\(f))"
        }
        let total = engine.batchQueue.count
        if total > 1 {
            return "[\(engine.currentBatchIndex + 1)/\(total)] \(src.baseName) | \(typeStr) | \(depthStr)"
        } else {
            return "\(src.baseName) | \(typeStr) | \(depthStr)"
        }
    }

    private func makeParamControl(title: String, field: NSTextField, tag: Int) -> NSView {
        let container = NSStackView()
        container.orientation = .horizontal
        container.spacing = 5
        container.alignment = .centerY

        let lbl = NSTextField(labelWithString: title)
        lbl.font = NSFont.systemFont(ofSize: 12.0, weight: .medium)
        lbl.textColor = NSColor(calibratedWhite: 0.85, alpha: 1.0)

        field.tag = tag
        field.delegate = self
        field.font = NSFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .regular)
        field.alignment = .right
        field.controlSize = .regular
        field.bezelStyle = .roundedBezel
        field.widthAnchor.constraint(equalToConstant: 52).isActive = true

        container.addArrangedSubview(lbl)
        container.addArrangedSubview(field)
        return container
    }

    private func styleActionButton(_ button: NSButton) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.bezelStyle = .rounded
        button.font = NSFont.systemFont(ofSize: 16.0, weight: .medium)
    }

    private func applyStickyPitch(_ raw: Float) -> Float {
        let mag = abs(raw)
        let lockZone: Float = 1.30
        let releaseEdge: Float = 3.30
        if mag <= lockZone {
            return 0.0
        }
        if mag < releaseEdge {
            let t = (mag - lockZone) / (releaseEdge - lockZone)
            let c2 = 2.0 * releaseEdge + lockZone
            let c3 = -(releaseEdge + lockZone)
            let smooth = (c2 * t * t) + (c3 * t * t * t)
            return (raw >= 0.0 ? 1.0 : -1.0) * smooth
        }
        return raw
    }

    private func wrapAngle(_ deg: Float) -> Float {
        var a = deg.truncatingRemainder(dividingBy: 360.0)
        if a > 180.0 { a -= 360.0 }
        if a < -180.0 { a += 360.0 }
        return a
    }

    private func syncFieldsFromCamera() {
        yawField.stringValue = String(format: "%.1f", camera.yaw)
        pitchField.stringValue = String(format: "%.1f", camera.pitch)
        fovField.stringValue = String(format: "%.1f", camera.fov)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        let normalized = field.stringValue.replacingOccurrences(of: ",", with: ".")
        guard let val = Float(normalized) else {
            rawDragPitch = camera.pitch
        syncFieldsFromCamera()
            return
        }
        switch field.tag {
        case 1: camera.yaw = wrapAngle(val)
        case 2: camera.pitch = max(-90.0, min(90.0, val))
        case 4: camera.fov = max(15.0, min(120.0, val))
        default: break
        }
        rawDragPitch = camera.pitch
        syncFieldsFromCamera()
        mtkView.setNeedsDisplay(mtkView.bounds)
    }

    func cleanupOnExit() {
        engine?.trashPendingExportedPatches()
    }

    func cancelActiveZoom() {
        mtkView?.stopZoomTimer()
    }

    private func confirmDiscardSessionIfNeeded(actionTitle: String, onConfirmed: @escaping () -> Void) {
        guard !isTransitioning else { return }
        if hasLoadedPanoramas, let win = view.window {
            cancelActiveZoom()
            let unimported = unimportedPatchesCount
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Discard Current Panorama?"
            if unimported > 0 {
                let patchWord = unimported == 1 ? "1 exported patch has" : "\(unimported) exported patches have"
                alert.informativeText = "You are in the middle of editing and \(patchWord) not been imported yet. Continuing will discard current progress and move temporary patch files to Trash."
            } else {
                alert.informativeText = "You currently have an open panorama in progress. Are you sure you want to end this session?"
            }
            alert.addButton(withTitle: actionTitle)
            alert.addButton(withTitle: "Cancel")

            alert.beginSheetModal(for: win) { response in
                if response == .alertFirstButtonReturn {
                    onConfirmed()
                }
            }
            return
        }
        onConfirmed()
    }

    @objc private func newFileClicked() {
        guard engine.source != nil, !isTransitioning else { return }
        confirmDiscardSessionIfNeeded(actionTitle: "New Session") { [weak self] in
            guard let self = self, self.engine.source != nil, !self.isTransitioning else { return }
            self.mtkView.stopZoomTimer()
            self.isTransitioning = true
            self.mtkView.isInteractionLocked = true
            self.dropOverlayView.isInteractionLocked = true
            self.updateButtonsState()
            self.fadeBackToStartScreen()
        }
    }

    @objc private func resetViewClicked() {
        guard !isTransitioning else { return }
        camera = CameraState()
        rawDragPitch = camera.pitch
        syncFieldsFromCamera()
        mtkView.setNeedsDisplay(mtkView.bounds)
    }

    @objc private func openFoto360Website() {
        if let url = URL(string: "https://foto360.pl") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func openFileDialog() {
        guard !isTransitioning else { return }
        if hasLoadedPanoramas, let win = view.window {
            cancelActiveZoom()
            let unimported = unimportedPatchesCount
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Start a New Session?"
            if unimported > 0 {
                let patchWord = unimported == 1 ? "1 exported patch has" : "\(unimported) exported patches have"
                alert.informativeText = "You are in the middle of editing and \(patchWord) not been imported yet. Starting a new session will discard current progress and move temporary patch files to Trash."
            } else {
                alert.informativeText = "You are currently in the middle of an active panorama session. Are you sure you want to discard it and load new files?"
            }
            alert.addButton(withTitle: "New Session")
            alert.addButton(withTitle: "Cancel")

            alert.beginSheetModal(for: win) { [weak self] response in
                guard let self = self, response == .alertFirstButtonReturn else { return }
                self.presentFileOpenPanel()
            }
            return
        }
        presentFileOpenPanel()
    }

    private func presentFileOpenPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.jpeg, .tiff, .folder]
        panel.begin { [weak self] resp in
            if resp == .OK {
                self?.handleOpenFiles(panel.urls)
            }
        }
    }

    func handleOpenFiles(_ urls: [URL]) {
        guard !isTransitioning else { return }
        mtkView.stopZoomTimer()
        setStatus("Scanning & loading panorama...")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            do {
                let src = try self.engine.startBatch(from: urls)
                DispatchQueue.main.async {
                    self.camera = CameraState()
                    self.syncFieldsFromCamera()
                    self.mtkView.hasLoadedPanorama = true
                    self.mtkView.alphaValue = 1.0
                    self.mtkView.isHidden = false
                    self.dropOverlayView.isHidden = true
                    self.updateButtonsState()
                    self.mtkView.setNeedsDisplay(self.mtkView.bounds)
                    self.view.window?.makeFirstResponder(self.mtkView)
                    self.setStatus(self.formatLoadedStatus(for: src))
                }
            } catch {
                DispatchQueue.main.async {
                    self.setStatus("Failed to load panorama", isError: true)
                    self.showAlert(title: "Could Not Open File", message: error.localizedDescription)
                }
            }
        }
    }

    @objc private func exportClicked() {
        guard engine.source != nil, !isTransitioning else { return }
        exportButton.isEnabled = false
        importButton.isEnabled = false
        setStatus("Exporting view (Lanczos-3)...")

        let currentCam = camera
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            do {
                let record = try self.engine.exportCurrentView(camera: currentCam)
                DispatchQueue.main.async {
                    self.updateButtonsState()
                    let total = self.engine.batchQueue.count
                    let prefix = total > 1 ? "[\(self.engine.currentBatchIndex + 1)/\(total)] " : ""
                    self.setStatus("\(prefix)Exported: \(record.fileURL.lastPathComponent) (\(record.width)x\(record.height) px)")
                }
            } catch {
                DispatchQueue.main.async {
                    self.updateButtonsState()
                    self.setStatus("Export failed", isError: true)
                    self.showAlert(title: "Export Error", message: error.localizedDescription)
                }
            }
        }
    }

    @objc private func importClicked() {
        guard engine.source != nil, !engine.exportedPatches.isEmpty, !isTransitioning else { return }
        exportButton.isEnabled = false
        importButton.isEnabled = false
        setStatus("Stitching panorama & saving LZW TIFF...")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            do {
                let result = try self.engine.importAllPatchesAndSave()
                DispatchQueue.main.async {
                    self.mtkView.setNeedsDisplay(self.mtkView.bounds)
                    self.playCompletionSound()

                    let outSummary = result.outputNames.count == 1
                        ? result.outputNames[0]
                        : "\(result.outputNames.count) files (*_edit.tif)"
                    self.setStatus("Saved: \(outSummary) (patched: \(result.appliedCount), unchanged: \(result.skippedUnchangedCount))")

                    self.isTransitioning = true
                    self.mtkView.isInteractionLocked = true
                    self.dropOverlayView.isInteractionLocked = true
                    self.updateButtonsState()

                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        if self.engine.hasNextBatchItem {
                            self.transitionToNextBatchPanorama()
                        } else {
                            self.fadeBackToStartScreen()
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.updateButtonsState()
                    self.setStatus("Import failed", isError: true)
                    self.showAlert(title: "Import Error", message: error.localizedDescription)
                }
            }
        }
    }

    private func transitionToNextBatchPanorama() {
        let nextIdx = engine.currentBatchIndex + 1
        let pxSize = max(128, Int(round(mtkView.bounds.width * (view.window?.backingScaleFactor ?? 2.0))))
        if let snap = engine.renderPreviewSnapshot(camera: camera, size: pxSize) {
            transitionSnapshotView.image = snap
            transitionSnapshotView.alphaValue = 1.0
            transitionSnapshotView.isHidden = false
        }
        engine.releaseLoadedPanoramaMemory()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            do {
                let nextSrc = try self.engine.loadBatchItem(at: nextIdx)
                DispatchQueue.main.async {
                    self.camera = CameraState()
                    self.syncFieldsFromCamera()
                    self.mtkView.setNeedsDisplay(self.mtkView.bounds)
                    self.setStatus(self.formatLoadedStatus(for: nextSrc))

                    NSAnimationContext.runAnimationGroup({ context in
                        context.duration = self.fadeDuration
                        context.allowsImplicitAnimation = true
                        context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                        self.transitionSnapshotView.animator().alphaValue = 0.0
                    }, completionHandler: {
                        self.transitionSnapshotView.isHidden = true
                        self.transitionSnapshotView.image = nil
                        self.isTransitioning = false
                        self.mtkView.isInteractionLocked = false
                        self.dropOverlayView.isInteractionLocked = false
                        self.updateButtonsState()
                        self.view.window?.makeFirstResponder(self.mtkView)
                    })
                }
            } catch {
                DispatchQueue.main.async {
                    self.transitionSnapshotView.isHidden = true
                    self.transitionSnapshotView.image = nil
                    self.setStatus("Failed to load next panorama", isError: true)
                    self.showAlert(title: "Batch Error", message: error.localizedDescription)
                    self.fadeBackToStartScreen()
                }
            }
        }
    }

    private func fadeBackToStartScreen(customStatus: String? = nil) {
        let wasBatch = engine.batchQueue.count > 1

        dropOverlayView.isDragTargeted = false
        dropOverlayView.isHidden = false
        mtkView.alphaValue = 1.0
        mtkView.isHidden = false

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = self.fadeDuration
            context.allowsImplicitAnimation = true
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            self.mtkView.animator().alphaValue = 0.0
        }, completionHandler: {
            self.mtkView.isHidden = true
            self.mtkView.alphaValue = 1.0
            self.engine.clearAll()
            self.camera = CameraState()
            self.syncFieldsFromCamera()
            self.mtkView.hasLoadedPanorama = false
            self.isTransitioning = false
            self.mtkView.isInteractionLocked = false
            self.dropOverlayView.isInteractionLocked = false
            self.updateButtonsState()
            self.mtkView.setNeedsDisplay(self.mtkView.bounds)
            self.setStatus(customStatus ?? (wasBatch ? "Batch completed - drop a 360° panorama" : "Ready - drop a 360° panorama"))
        })
    }

    private func updateButtonsState() {
        let hasPano = (engine.source != nil) && !isTransitioning
        newFileButton.isEnabled = hasPano
        exportButton.isEnabled = hasPano
        resetViewButton.isEnabled = hasPano
        yawField.isEnabled = hasPano
        pitchField.isEnabled = hasPano
        fovField.isEnabled = hasPano

        let count = engine.exportedPatches.count
        importButton.isEnabled = hasPano && count > 0
        importButton.title = count > 0 ? "IMPORT (\(count))" : "IMPORT"
    }

    private func playCompletionSound() {
        let soundURL = URL(fileURLWithPath: "/System/Library/Sounds/Blow.aiff")
        if let sound = NSSound(contentsOf: soundURL, byReference: true) {
            sound.play()
        } else {
            NSSound.beep()
        }
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if let win = view.window {
            alert.beginSheetModal(for: win, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }

    // MARK: - MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        mtkView.setNeedsDisplay(mtkView.bounds)
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let rpd = view.currentRenderPassDescriptor,
              let cmd = engine.commandQueue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else {
            return
        }

        if engine.source != nil {
            let basis = camera.basisVectors()
            let mode: Int32 = (engine.previewEquiTexture != nil) ? 0 : 1
            var uniforms = PreviewUniformsSwift(
                camForward: basis.forward,
                camRight: basis.right,
                camUp: basis.up,
                tanHalfFov: basis.tanHalfFov,
                mode: mode
            )

            enc.setRenderPipelineState(engine.previewPipeline)
            if let eqTex = engine.previewEquiTexture {
                enc.setFragmentTexture(eqTex, index: 0)
            }
            if let cuTex = engine.previewCubeTexture {
                enc.setFragmentTexture(cuTex, index: 1)
            }
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<PreviewUniformsSwift>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }

        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }

        }
