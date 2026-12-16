import AssistantCore
import SwiftUI

private final class PillPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@main @MainActor final class OpenSkydive: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let desktop = MacDesktop()
    private let voice = Dictation()
    private let practiceVoice = Dictation()
    private let lab = Playground()
    private let guide = GuideSession()
    private lazy var live = LiveSession(desktop: desktop)
    private lazy var loop = TaskLoop(desktop: desktop)
    private lazy var bar = BarController(desktop: desktop)
    private var pill: NSPanel!
    private var settingsWindow: NSPanel?
    private var workspace: NSPanel?
    private var localStop: Any?
    private lazy var dockIcon = DockIcon(frame: NSRect(origin: .zero, size: NSApp.dockTile.size))
    private var statusItem: NSStatusItem?
    private var panels: [NSPanel] { [pill, settingsWindow, workspace].compactMap { $0 } }
    private var currentScreen: NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
    }
    private var busy: Bool {
        bar.busy || loop.phase.running || voice.busy || lab.running || guide.running
            || practiceVoice.busy || live.loop.active || !bar.settings.directory.busy.isEmpty
    }

    static func main() {
        if CommandLine.arguments.dropFirst().first == "--print-mcp-config" {
            do { print(try MCPSetup.configuration(for: MCPSetup.executable)) }
            catch { exit(1) }
            return
        }
        if CommandLine.arguments.dropFirst().first == "--mcp" { AgentServer.run(); return }
        let app = NSApplication.shared
        let delegate = OpenSkydive()
        let args = Array(CommandLine.arguments.dropFirst())
        if args.first == "--nexting-session" {
            guard args.count == 3,
                  let selection = try? NextingSelection(localDeviceID: args[1], row: Data(args[2].utf8)) else {
                FileHandle.standardError.write(Data("Expected a local Nexting device ID and matching cc/codex session row.\n".utf8))
                exit(64)
            }
            delegate.bar.settings.handoff = selection
        }
        app.delegate = delegate
        // Launch as an agent so --mcp never creates a Dock tile. Promote only the desktop UI.
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: L("Model & Voice…"), action: #selector(configure), keyEquivalent: ",").target = self
        app.addItem(withTitle: L("Workspace"), action: #selector(showWorkspace), keyEquivalent: "1").target = self
        app.addItem(withTitle: L("Back to floating bar"), action: #selector(showBar), keyEquivalent: "0").target = self
        app.addItem(.separator())
        app.addItem(withTitle: L("Close window"), action: #selector(closeCurrent), keyEquivalent: "w").target = self
        app.addItem(.separator())
        app.addItem(withTitle: L("Quit OpenSkydive"), action: #selector(quit), keyEquivalent: "q").target = self
        menu.addItem(withTitle: "OpenSkydive", action: nil, keyEquivalent: "").submenu = app
        let edit = NSMenu(title: L("Edit"))
        for (title, selector, key) in [(L("Undo"), "undo:", "z"), (L("Cut"), "cut:", "x"),
                                       (L("Copy"), "copy:", "c"), (L("Paste"), "paste:", "v"),
                                       (L("Select All"), "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        menu.addItem(withTitle: L("Edit"), action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = menu

        pill = PillPanel(contentRect: NSRect(x: 0, y: 0, width: Studio.width, height: Studio.height),
                         styleMask: [.borderless], backing: .buffered, defer: false)
        pill.isOpaque = false
        pill.title = L("OpenSkydive · Floating bar")
        pill.backgroundColor = .clear
        pill.hasShadow = false
        pill.animationBehavior = .none
        pill.acceptsMouseMovedEvents = true
        position(pill, initial: true)
        let host = NSHostingView(rootView: BarSurface(bar: bar, configure: { [weak self] in self?.configure() },
                                                       dismiss: { [weak self] in self?.hideBar() },
                                                       resize: { [weak self] height in self?.resize(height) }))
        host.sizingOptions = []
        pill.contentView = host
        prepare(pill)
        installStatusItem()
        bar.settings.directory.start()
        if bar.settings.handoff != nil || CommandLine.arguments.contains("--permissions") || CommandLine.arguments.contains("--settings") || CommandLine.arguments.contains("--agent-settings") {
            configure()
        } else if !CommandLine.arguments.contains("--background") { showBar() }
        localStop = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self, self.busy else { return event }
            self.stopAll()
            return nil
        }
        desktop.takeover = { [weak self] in
            guard let self else { return }
            if self.bar.loop.active { self.bar.session.userTookOver() }
            if self.live.loop.active { self.live.userTookOver() }
            self.loop.userTookOver()
        }
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        let icon = NSImage(systemSymbolName: "paperplane.fill", accessibilityDescription: "OpenSkydive")
        icon?.isTemplate = true
        item.button?.image = icon
        item.button?.toolTip = "OpenSkydive"
        item.button?.setAccessibilityLabel("OpenSkydive")
        let menu = NSMenu(title: "OpenSkydive")
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func command(_ title: String, _ symbol: String, _ selector: Selector, enabled: Bool = true) {
            let item = menu.addItem(withTitle: title, action: selector, keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.isEnabled = enabled
        }
        menu.addItem(withTitle: "OpenSkydive", action: nil, keyEquivalent: "").isEnabled = false
        if pill.isVisible {
            if pill.screen != currentScreen {
                command(L("Move to this display"), "display", #selector(showBar))
            }
            command(busy ? L("Stop and hide bar") : L("Hide bar"), "eye.slash", #selector(hideBar))
        } else {
            command(L("Show bar"), "rectangle.on.rectangle", #selector(showBar))
        }
        command(L("Settings…"), "slider.horizontal.3", #selector(configure))
        command(L("Workspace"), "rectangle.split.2x1", #selector(showWorkspace))
        menu.addItem(.separator())
        command(L("Stop all tasks"), "stop.circle", #selector(stopAll), enabled: busy)
        menu.addItem(.separator())
        command(L("Quit OpenSkydive"), "power", #selector(quit))
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func stopAll() {
        stop()
        for peer in bar.settings.directory.busy { bar.settings.directory.revoke(peer) }
    }

    @objc private func hideBar() {
        stopAll()
        bar.forgetCommands()
        bar.settings.live = false
        dockIcon.animate(pill, opening: false)
        pill.orderOut(nil)
        desktop.panel = nil
    }

    @objc private func closeCurrent() {
        if pill.isVisible { hideBar() }
        else if panels.contains(where: { $0.isVisible }) { showBar() }
    }

    func applicationDidHide(_ notification: Notification) {
        if let pill { dockIcon.settle(pill, visible: false) }
    }

    func applicationDidUnhide(_ notification: Notification) {
        if let pill { dockIcon.settle(pill, visible: pill.isVisible) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // The status item's backing window may still be visible when all panels are hidden.
        guard pill != nil else { return true }
        if let panel = panels.first(where: { $0.isVisible }) { present(panel) }
        else { showBar() }
        return false
    }

    private func resize(_ height: CGFloat) {
        var rect = pill.frame
        rect.size.height = height
        if let screen = pill.screen?.visibleFrame {
            rect.origin.y = max(screen.minY, min(rect.minY, screen.maxY - height))
        }
        pill.setFrame(rect, display: true)
    }

    private func prepare(_ window: NSPanel) {
        window.isFloatingPanel = true
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.delegate = self
    }

    // AppKit screen coordinates may be negative on secondary displays.
    // Preserve a dragged position on the same display. Only relocate on open.
    private func position(_ panel: NSPanel, initial: Bool = false) {
        guard let screen = currentScreen else { return }
        let bounds = screen.visibleFrame
        var frame = panel.frame
        if initial || panel.screen != screen {
            frame.origin.x = bounds.midX - frame.width / 2
            frame.origin.y = panel === pill ? bounds.minY + 65 : bounds.midY - frame.height / 2
        }
        frame.origin.x = max(bounds.minX, min(frame.minX, bounds.maxX - frame.width))
        frame.origin.y = max(bounds.minY, min(frame.minY, bounds.maxY - frame.height))
        panel.setFrameOrigin(frame.origin)
    }

    private func present(_ panel: NSPanel) {
        let opening = panel === pill && !panel.isVisible && !panels.contains { $0.isVisible }
        if !panel.isVisible { stop() }
        for other in panels where other !== panel {
            other.orderOut(nil)
        }
        desktop.panel = panel
        position(panel)
        NSApp.activate()
        if opening {
            dockIcon.animate(pill, opening: true)
        } else {
            dockIcon.settle(pill, visible: panel === pill)
        }
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func showBar() {
        if !bar.settings.allowClick && !bar.settings.allowType { bar.settings.live = false }
        present(pill)
    }

    @objc private func configure() {
        if let settingsWindow { present(settingsWindow); return }
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Studio.settingsSize.width, height: Studio.settingsSize.height),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "OpenSkydive"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        let host = NSHostingView(rootView: ModelSettingsView(settings: bar.settings,
            done: { [weak self] in self?.showBar() }, workbench: { [weak self] in self?.showWorkspace() }))
        host.safeAreaRegions = []
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(NSRect(origin: .zero, size: Studio.settingsSize), display: false)
        prepare(window)
        window.center()
        settingsWindow = window
        present(window)
    }

    @objc private func showWorkspace() {
        if let workspace { present(workspace); return }
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 490, height: 640),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L("OpenSkydive · Workspace")
        window.titlebarAppearsTransparent = true
        prepare(window)
        let host = NSHostingView(rootView: WorkspaceView(loop: loop, voice: voice, practiceVoice: practiceVoice,
                                                         lab: lab, guide: guide, live: live))
        host.sizingOptions = []
        window.contentView = host
        window.contentMinSize = NSSize(width: 426, height: 420)
        window.center()
        workspace = window
        present(window)
    }

    private func stop() {
        bar.stop()
        if live.loop.active { live.loop.stop() }
        if lab.running { lab.stop() }
        guide.stop()
        practiceVoice.stop()
        loop.stop()
        voice.stop()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Reuse the same windows and in-memory configuration until explicit quit.
        if sender === pill { hideBar() } else { showBar() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let pill { dockIcon.settle(pill, visible: false) }
        stop()
        bar.settings.directory.stop()
        bar.settings.directory.revokeOnExit()
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        if let localStop { NSEvent.removeMonitor(localStop) }
    }
}
