import AppKit

/// The plane leaves its recess while the floating bar is on screen.
/// When it lands, let the system draw the original, full-resolution icon.
@MainActor final class DockIcon: NSView {
    private let mark = NSImage(named: "Mark")
    private var flight: Task<Void, Never>?
    private var distance: CGFloat = 0
    private var barVisible = false

    func setBarVisible(_ barVisible: Bool) {
        guard self.barVisible != barVisible, mark != nil else { return }
        self.barVisible = barVisible
        flight?.cancel()
        let tile = NSApp.dockTile
        tile.contentView = self
        let start = distance
        let end: CGFloat = barVisible ? 1 : 0
        let duration = abs(end - start) * (barVisible ? 0.26 : 0.32)
        if duration < 0.02 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            update(end)
            return
        }
        flight = Task { [weak self] in
            let began = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                let t = min(1, (ProcessInfo.processInfo.systemUptime - began) / duration)
                self?.update(t == 1 ? end : start + (end - start) * t * t * (3 - 2 * t))
                if t == 1 { return }
                do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
            }
        }
    }

    private func update(_ value: CGFloat) {
        distance = value
        if !barVisible && value == 0 { NSApp.dockTile.contentView = nil }
        NSApp.dockTile.display()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let mark, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: bounds.width / 128, y: bounds.height / 128)
        let canvas = NSRect(x: 0, y: 0, width: 128, height: 128)
        mark.draw(in: canvas)
        guard distance > 0 else { return }

        // Trace the plane in Mark.png in AppKit's bottom-left coordinate system.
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

        NSColor(calibratedRed: 0.47, green: 0.69, blue: 0.93, alpha: distance * 0.46).setFill()
        canvas.fill(using: .sourceAtop)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -1.4), blur: 1.5,
                          color: NSColor.white.withAlphaComponent(0.55).cgColor)
        NSGradient(starting: NSColor(srgbRed: 0.02, green: 0.09, blue: 0.29, alpha: 1),
                   ending: NSColor(srgbRed: 0.1, green: 0.3, blue: 0.61, alpha: 1))?.draw(in: plane, angle: -90)
        context.restoreGState()

        if distance < 1 {
            context.translateBy(x: 53 * distance, y: 46 * distance)
            plane.addClip()
            mark.draw(in: canvas, from: .zero, operation: .sourceOver, fraction: 1 - distance * distance)
        }
    }
}
