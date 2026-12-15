import AppKit
import AssistantCore

/// Only the main app owns this tile. The MCP agent stays accessory-only.
@MainActor final class DockIcon: NSView {
    private let mark = NSImage(named: "Mark")
    private var flight: Task<Void, Never>?
    private var progress: CGFloat = 0
    private var bend: CGFloat = 1
    private var origin: CGRect?
    private var cachedTile: CGRect?
    private var lookup: Task<Void, Never>?
    private var overlay: NSPanel?

    // Reuse the plane silhouette for both the empty socket and the moving plane.
    fileprivate static let plane: NSBezierPath = {
        let plane = NSBezierPath()
        plane.move(to: NSPoint(x: 38, y: 63))
        plane.curve(to: NSPoint(x: 82, y: 86), controlPoint1: NSPoint(x: 54, y: 72), controlPoint2: NSPoint(x: 68, y: 79))
        plane.curve(to: NSPoint(x: 88, y: 81), controlPoint1: NSPoint(x: 87, y: 89), controlPoint2: NSPoint(x: 90, y: 86))
        plane.line(to: NSPoint(x: 71, y: 40))
        plane.curve(to: NSPoint(x: 64, y: 39), controlPoint1: NSPoint(x: 70, y: 37), controlPoint2: NSPoint(x: 67, y: 36))
        plane.line(to: NSPoint(x: 60, y: 45))
        plane.line(to: NSPoint(x: 54, y: 40))
        plane.curve(to: NSPoint(x: 47, y: 44), controlPoint1: NSPoint(x: 50, y: 37), controlPoint2: NSPoint(x: 47, y: 39))
        plane.line(to: NSPoint(x: 49, y: 55))
        plane.line(to: NSPoint(x: 38, y: 56))
        plane.curve(to: NSPoint(x: 38, y: 63), controlPoint1: NSPoint(x: 34, y: 56), controlPoint2: NSPoint(x: 34, y: 61))
        plane.close()
        return plane
    }()

    override func draw(_ dirtyRect: NSRect) {
        guard let mark, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: bounds.width / 128, y: bounds.height / 128)
        let canvas = NSRect(x: 0, y: 0, width: 128, height: 128)
        mark.draw(in: canvas)
        NSColor(srgbRed: 0.44, green: 0.63, blue: 1, alpha: 0.29).setFill()
        canvas.fill(using: .sourceAtop)
        let inset = NSBezierPath(ovalIn: NSRect(x: 29, y: 29, width: 70, height: 70))
        NSGradient(starting: NSColor(srgbRed: 0.03, green: 0.19, blue: 0.59, alpha: 1),
                   ending: NSColor(srgbRed: 0.01, green: 0.14, blue: 0.47, alpha: 1))?.draw(in: inset, angle: -90)
        NSColor.white.withAlphaComponent(0.38).setStroke()
        inset.stroke()
        NSColor.white.withAlphaComponent(0.21).setFill()
        Self.plane.fill()
    }

    private func setEmpty(_ empty: Bool) {
        let tile = NSApp.dockTile
        guard (tile.contentView === self) != empty else { return }
        tile.contentView = empty ? self : nil
        tile.display()
    }

    func settle(_ panel: NSPanel, visible: Bool) {
        flight?.cancel()
        flight = nil
        progress = visible ? 1 : 0
        overlay?.orderOut(nil)
        panel.alphaValue = 1
        panel.ignoresMouseEvents = false
        setEmpty(visible && mark != nil)
        if visible { refreshTile() }
    }

    func animate(_ panel: NSPanel, opening: Bool) {
        let end: CGFloat = opening ? 1 : 0
        let duration = abs(end - progress) * (opening ? BarFlight.openDuration : BarFlight.closeDuration)
        guard let mark, duration > 0.015, let screen = panel.screen ?? NSScreen.main,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            settle(panel, visible: opening)
            return
        }

        // Keep the same curve on rapid reversals so the plane never teleports.
        if flight == nil {
            origin = tileFrame(on: screen)
            bend = opening ? 1 : -1
        }
        guard let origin else { settle(panel, visible: opening); return }
        flight?.cancel()
        let window = overlay ?? makeOverlay()
        overlay = window
        let view = window.contentView as? FlightView ?? FlightView(mark: mark)
        if window.contentView !== view { window.contentView = view }
        let start = progress
        setEmpty(true)
        panel.ignoresMouseEvents = true
        func render(_ p: CGFloat) {
            progress = p
            let frame = panel.frame
            let bar = CGRect(x: frame.minX + 16, y: frame.minY + 16,
                             width: Studio.width - 32, height: 64)
            let pose = BarFlight(progress: p, from: origin, to: bar, bend: bend)
            window.setFrameOrigin(NSPoint(x: pose.center.x - window.frame.width / 2,
                                          y: pose.center.y - window.frame.height / 2))
            view.pose = pose
            view.display()
            window.alphaValue = opening ? 1 - pose.controls : 1
            // Fade only the overlay. Fading both windows would expose the desktop between them.
            if opening { panel.alphaValue = pose.controls > 0 ? 1 : 0 }
        }
        render(start)
        window.orderFrontRegardless()
        flight = Task { @MainActor [weak self, weak panel] in
            let began = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                guard let self, let panel else { return }
                let t = (ProcessInfo.processInfo.systemUptime - began) / duration
                if t >= 1 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    self.settle(panel, visible: opening)
                    return
                }
                render(start + (end - start) * t)
                do { try await Task.sleep(for: .milliseconds(15)) } catch { return }
            }
        }
    }

    private func makeOverlay() -> NSPanel {
        // A small, click-through drawing surface, never a second interactive bar.
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Studio.width + 32, height: 128),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .popUpMenu
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.animationBehavior = .none
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.setAccessibilityElement(false)
        return window
    }

    // Cache our own tile between transitions. AX is optional and never prompts.
    // Do not delay the animation waiting for the Dock process to respond.
    private func refreshTile() {
        guard AXIsProcessTrusted(), lookup == nil, let top = NSScreen.screens.first?.frame.maxY,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return }
        let pid = dock.processIdentifier
        lookup = Task { [weak self] in
            let tile = await Task.detached(priority: .utility) { Self.readTile(pid: pid, top: top) }.value
            if let tile { self?.cachedTile = tile }
            self?.lookup = nil
        }
    }

    private nonisolated static func readTile(pid: pid_t, top: CGFloat) -> CGRect? {
        func read<T>(_ item: AXUIElement, _ key: String) -> T? {
            var value: CFTypeRef?
            AXUIElementSetMessagingTimeout(item, 0.05)
            guard AXUIElementCopyAttributeValue(item, key as CFString, &value) == .success else { return nil }
            return value as? T
        }
        let root = AXUIElementCreateApplication(pid)
        let bundle = Bundle.main.bundleURL.resolvingSymlinksInPath()
        let lists: [AXUIElement] = read(root, kAXChildrenAttribute) ?? []
        for list in lists {
            let items: [AXUIElement] = read(list, kAXChildrenAttribute) ?? []
            for item in items {
                guard let url: URL = read(item, kAXURLAttribute), url.resolvingSymlinksInPath() == bundle,
                      let position: AXValue = read(item, kAXPositionAttribute),
                      let dimensions: AXValue = read(item, kAXSizeAttribute) else { continue }
                var point = CGPoint.zero, size = CGSize.zero
                guard AXValueGetValue(position, .cgPoint, &point), AXValueGetValue(dimensions, .cgSize, &size),
                      size.width > 0, size.height > 0 else { return nil }
                return CGRect(x: point.x, y: top - point.y - size.height, width: size.width, height: size.height)
            }
        }
        return nil
    }

    private func tileFrame(on screen: NSScreen) -> CGRect {
        let frame = screen.frame, visible = screen.visibleFrame
        let mouse = NSEvent.mouseLocation
        // A Dock click gives us a launch point even without Accessibility access.
        let nearEdge = min(mouse.y - frame.minY, mouse.x - frame.minX, frame.maxX - mouse.x) < 72
        if progress == 0, frame.contains(mouse), mouse.y < visible.maxY,
           !visible.contains(mouse) || (nearEdge && origin != nil) {
            if let cachedTile, cachedTile.contains(mouse) { return cachedTile }
            let click = CGRect(x: mouse.x - 20, y: mouse.y - 20, width: 40, height: 40)
            cachedTile = click
            return click
        }
        if let cachedTile, frame.contains(NSPoint(x: cachedTile.midX, y: cachedTile.midY)) { return cachedTile }
        let left = visible.minX - frame.minX, right = frame.maxX - visible.maxX
        if max(left, right) > 12 {
            let x = left > right ? frame.minX + left / 2 : frame.maxX - right / 2
            return CGRect(x: x - 20, y: visible.midY - 20, width: 40, height: 40)
        }
        return CGRect(x: visible.midX - 20, y: frame.minY + max(0, (visible.minY - frame.minY - 40) / 2),
                      width: 40, height: 40)
    }
}

@MainActor private final class FlightView: NSView {
    let mark: NSImage
    var pose: BarFlight?

    init(mark: NSImage) {
        self.mark = mark
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let pose, let context = NSGraphicsContext.current?.cgContext else { return }
        dirtyRect.fill(using: .clear)
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: bounds.midX, y: bounds.midY)
        let rect = CGRect(x: -pose.size.width / 2, y: -pose.size.height / 2,
                          width: pose.size.width, height: pose.size.height)
        let r = rect.height / 2
        let shell = NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r)
        if pose.shellOpacity > 0 {
            context.saveGState()
            context.setAlpha(pose.shellOpacity)
            context.setShadow(offset: CGSize(width: 0, height: -5), blur: 13,
                              color: NSColor.black.withAlphaComponent(0.19).cgColor)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            let top = NSColor.systemBlue.blended(withFraction: pose.surfaceMix, of: Studio.barBackground)
            let bottom = NSColor(srgbRed: 0.02, green: 0.15, blue: 0.56, alpha: 1)
                .blended(withFraction: pose.surfaceMix, of: Studio.barBackground)
            NSGradient(starting: top ?? Studio.barBackground, ending: bottom ?? Studio.barBackground)?.draw(in: shell, angle: -90)
            NSColor.separatorColor.setStroke()
            shell.stroke()
            context.endTransparencyLayer()
            context.restoreGState()
        }
        context.translateBy(x: pose.logoOffset, y: 0)
        if pose.logo > 0 {
            mark.draw(in: NSRect(x: -23, y: -23, width: 46, height: 46),
                      from: .zero, operation: .sourceOver, fraction: pose.logo)
        }
        if pose.logo < 1 {
            context.rotate(by: pose.rotation)
            context.scaleBy(x: pose.planeSize / 52, y: pose.planeSize / 52)
            context.translateBy(x: -62, y: -62)
            context.setAlpha(1 - pose.logo)
            context.setShadow(offset: CGSize(width: 0, height: -2), blur: 4,
                              color: NSColor.black.withAlphaComponent(0.4).cgColor)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            NSGradient(starting: NSColor(srgbRed: 0.87, green: 1, blue: 1, alpha: 1),
                       ending: NSColor(srgbRed: 0.52, green: 0.82, blue: 1, alpha: 1))?.draw(in: DockIcon.plane, angle: -90)
            NSColor(srgbRed: 0.11, green: 0.36, blue: 0.76, alpha: 0.4).setStroke()
            DockIcon.plane.stroke()
            context.endTransparencyLayer()
        }
    }
}
