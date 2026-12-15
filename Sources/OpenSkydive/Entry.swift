import AssistantCore
import SwiftUI

@main @MainActor final class OpenSkydive: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let desktop = MacDesktop()
    private let voice = Dictation()
    private let practiceVoice = Dictation()
    private let lab = Playground()
    private let guide = GuideSession()
    private lazy var live = LiveSession(desktop: desktop)
    private lazy var loop = TaskLoop(desktop: desktop)
    private var panel: NSPanel?
    private var localStop: Any?

    static func main() {
        let app = NSApplication.shared
        let delegate = OpenSkydive()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: "退出 OpenSkydive", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "OpenSkydive", action: nil, keyEquivalent: "").submenu = app
        let edit = NSMenu(title: "编辑")
        for (title, selector, key) in [("撤销", "undo:", "z"), ("剪切", "cut:", "x"),
                                       ("拷贝", "copy:", "c"), ("粘贴", "paste:", "v"),
                                       ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        menu.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = menu

        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 490, height: 640),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "OpenSkydive"
        window.titlebarAppearsTransparent = true
        window.isFloatingPanel = true
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: WorkspaceView(loop: loop, voice: voice, practiceVoice: practiceVoice, lab: lab, guide: guide, live: live))
        host.sizingOptions = []
        window.contentView = host
        window.contentMinSize = NSSize(width: 426, height: 420)
        window.delegate = self
        window.center()
        desktop.panel = window
        panel = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        localStop = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self, self.loop.phase.running || self.voice.busy || self.lab.running || self.guide.running || self.practiceVoice.busy || self.live.loop.active else { return event }
            self.stop()
            return nil
        }
        desktop.takeover = { [weak self] in
            guard let self else { return }
            if self.live.loop.active { self.live.loop.stop("你已接管，协作停止。已发出的输入无法撤回。") }
            self.loop.userTookOver()
        }
    }

    private func stop() {
        if live.loop.active { live.loop.stop() }
        if lab.running { lab.stop() }
        guide.stop()
        practiceVoice.stop()
        loop.stop()
        voice.stop()
    }

    func windowWillClose(_ notification: Notification) {
        stop()
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        stop()
        if let localStop { NSEvent.removeMonitor(localStop) }
    }
}
