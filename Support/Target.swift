import AppKit

/// A throwaway local window. It never opens a document or writes its contents.
@main @MainActor final class TestTarget: NSObject, NSApplicationDelegate, NSTextFieldDelegate {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 310),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
    let field = NSTextField(frame: NSRect(x: 30, y: 60, width: 480, height: 42))
    let status = NSTextField(labelWithString: "等待点击")
    let button = NSButton(title: "Activate", target: nil, action: nil)

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = TestTarget()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "OpenSkydive · 本机测试窗口"
        window.isReleasedWhenClosed = false
        let tip = NSTextField(labelWithString: "先点击下方按钮，再输入文字。关闭后清空。")
        tip.frame = NSRect(x: 30, y: 246, width: 490, height: 30)
        tip.font = .systemFont(ofSize: 17, weight: .medium)
        window.contentView?.addSubview(tip)
        button.target = self
        button.action = #selector(activateInput)
        button.bezelStyle = .regularSquare
        button.frame = NSRect(x: 30, y: 146, width: 210, height: 70)
        button.font = .systemFont(ofSize: 24, weight: .medium)
        window.contentView?.addSubview(button)
        status.frame = NSRect(x: 274, y: 164, width: 235, height: 30)
        status.font = .systemFont(ofSize: 18)
        window.contentView?.addSubview(status)
        field.font = .systemFont(ofSize: 23)
        field.placeholderString = "输入区"
        field.isEnabled = false
        field.delegate = self
        window.contentView?.addSubview(field)
        if let screen = NSScreen.screens.first {
            let area = screen.visibleFrame
            window.setFrameTopLeftPoint(NSPoint(x: area.midX - 270, y: area.midY + 170))
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        event("ready")
    }

    private func event(_ name: String) {
        FileHandle.standardOutput.write(Data((name + "\n").utf8))
    }

    @objc private func activateInput() {
        status.stringValue = "已点击"
        field.isEnabled = true
        window.makeFirstResponder(field)
        event("clicked")
    }

    func controlTextDidChange(_ notification: Notification) {
        status.stringValue = "已收到 \(field.stringValue.count) 个字符"
        if field.stringValue == "Sky42" { event("matched") }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
