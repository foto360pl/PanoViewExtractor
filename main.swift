import Cocoa

final class SheetActionHandler: NSObject {
    private let onComplete: (Bool) -> Void
    init(onComplete: @escaping (Bool) -> Void) {
        self.onComplete = onComplete
    }
    @objc func confirmClicked(_ sender: Any?) { onComplete(true) }
    @objc func cancelClicked(_ sender: Any?) { onComplete(false) }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var mainVC: MainViewController!
    private var allowImmediateClose: Bool = false
    private var isClosePromptVisible: Bool = false
    private var preZoomFrame: NSRect?
    private var activeSheetHandler: SheetActionHandler?

    // Content height = contentWidth + 146 so mtkView remains a strict 1:1 square (620x620 default -> 660x806)
    private let verticalChromeOffset: CGFloat = 153.0
    private let minContentWidth: CGFloat = 510.0

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()

        mainVC = MainViewController()
        let contentRect = NSRect(x: 0, y: 0, width: 660, height: 660 + verticalChromeOffset)
        window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "PanoView Extractor"
        window.contentViewController = mainVC
        window.appearance = NSAppearance(named: .darkAqua)
        window.isMovableByWindowBackground = false
        window.contentMinSize = NSSize(width: minContentWidth, height: minContentWidth + verticalChromeOffset)
        window.delegate = self
        window.collectionBehavior = [.fullScreenNone]
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        let currentFrame = sender.frame
        let currentContent = sender.contentRect(forFrameRect: currentFrame)
        let titleBarHeight = currentFrame.height - currentContent.height

        let targetContentW = max(minContentWidth, frameSize.width)
        let targetContentH = targetContentW + verticalChromeOffset
        return NSSize(width: targetContentW, height: targetContentH + titleBarHeight)
    }

    func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool {
        guard let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else {
            return false
        }
        if let saved = preZoomFrame {
            preZoomFrame = nil
            window.setFrame(saved, display: true, animate: true)
            return false
        }

        let current = window.frame
        preZoomFrame = current

        let aspect = current.height > 0 ? (current.width / current.height) : (16.0 / 10.0)
        var targetWidth = round(visible.height * aspect)
        targetWidth = max(window.minSize.width, min(visible.width, targetWidth))

        var targetX = round(current.midX - targetWidth * 0.5)
        targetX = max(visible.minX, min(visible.maxX - targetWidth, targetX))

        let targetFrame = NSRect(x: targetX, y: visible.minY, width: targetWidth, height: visible.height)
        window.setFrame(targetFrame, display: true, animate: true)
        return false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if allowImmediateClose { return true }
        guard let vc = mainVC, vc.hasLoadedPanoramas else { return true }
        presentCloseConfirmationSheet(isAppQuit: false)
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if allowImmediateClose { return .terminateNow }
        guard let vc = mainVC, vc.hasLoadedPanoramas else { return .terminateNow }
        presentCloseConfirmationSheet(isAppQuit: true)
        return .terminateLater
    }

    func windowDidResignKey(_ notification: Notification) {
        mainVC?.cancelActiveZoom()
    }

    private func makeWarningTriangleIcon() -> NSImage {
        let size = NSSize(width: 64, height: 64)
        return NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()

            let top = CGPoint(x: 32.0, y: 58.0)
            let right = CGPoint(x: 59.0, y: 9.0)
            let left = CGPoint(x: 5.0, y: 9.0)
            let r: CGFloat = 5.0

            let path = CGMutablePath()
            path.move(to: CGPoint(x: (top.x + left.x) * 0.5, y: (top.y + left.y) * 0.5))
            path.addArc(tangent1End: top, tangent2End: right, radius: r)
            path.addArc(tangent1End: right, tangent2End: left, radius: r)
            path.addArc(tangent1End: left, tangent2End: top, radius: r)
            path.closeSubpath()

            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -1.5), blur: 3.0, color: NSColor.black.withAlphaComponent(0.35).cgColor)
            ctx.addPath(path)
            ctx.setFillColor(NSColor(calibratedRed: 0.98, green: 0.78, blue: 0.08, alpha: 1.0).cgColor)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            let gradColors = [
                NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.18, alpha: 1.0).cgColor,
                NSColor(calibratedRed: 0.94, green: 0.68, blue: 0.02, alpha: 1.0).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: gradColors, locations: [0.0, 1.0]) {
                ctx.drawLinearGradient(grad, start: CGPoint(x: 32, y: 58), end: CGPoint(x: 32, y: 8), options: [])
            }
            ctx.restoreGState()

            ctx.addPath(path)
            ctx.setLineWidth(1.5)
            ctx.setStrokeColor(NSColor(calibratedRed: 0.72, green: 0.48, blue: 0.0, alpha: 0.9).cgColor)
            ctx.strokePath()

            let markColor = NSColor(calibratedRed: 0.12, green: 0.11, blue: 0.08, alpha: 1.0).cgColor
            ctx.setFillColor(markColor)
            let barPath = CGPath(roundedRect: CGRect(x: 29.2, y: 24.0, width: 5.6, height: 19.0), cornerWidth: 2.8, cornerHeight: 2.8, transform: nil)
            ctx.addPath(barPath)
            ctx.fillPath()
            ctx.fillEllipse(in: CGRect(x: 29.0, y: 14.5, width: 6.0, height: 6.0))

            ctx.restoreGState()
            return true
        }
    }

    private func presentCloseConfirmationSheet(isAppQuit: Bool) {
        mainVC?.cancelActiveZoom()
        if isClosePromptVisible {
            if isAppQuit {
                NSApp.reply(toApplicationShouldTerminate: false)
            }
            return
        }

        isClosePromptVisible = true
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)

        let unimported = mainVC?.unimportedPatchesCount ?? 0
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Close PanoView Extractor?"
        if unimported > 0 {
            let patchWord = unimported == 1 ? "1 exported patch has" : "\(unimported) exported patches have"
            alert.informativeText = "A panorama is currently loaded and \(patchWord) not been imported yet. Closing now will move temporary patch files to Trash."
        } else {
            alert.informativeText = "A panorama session is currently open. Are you sure you want to close the application?"
        }
        alert.addButton(withTitle: "Close & Quit")
        alert.addButton(withTitle: "Cancel")

        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self = self else { return }
            self.isClosePromptVisible = false
            let confirmed = (response == .alertFirstButtonReturn)
            if confirmed {
                self.allowImmediateClose = true
                if isAppQuit {
                    NSApp.reply(toApplicationShouldTerminate: true)
                } else {
                    self.window.close()
                }
            } else if isAppQuit {
                NSApp.reply(toApplicationShouldTerminate: false)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        mainVC?.cleanupOnExit()
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let urls = filenames.map { URL(fileURLWithPath: $0) }
        mainVC?.handleOpenFiles(urls)
        NSApp.reply(toOpenOrPrint: .success)
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit PanoView Extractor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Open Panorama or Folder...", action: #selector(openDocument(_:)), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenuItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func openDocument(_ sender: Any?) {
        mainVC?.openFileDialog()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
