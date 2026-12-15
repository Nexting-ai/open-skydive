import AppKit
import AssistantCore

/// Fixed local acceptance action. The transcript never supplies a coordinate,
/// keyboard value or target. A fresh helper owns the window and both receipts.
@MainActor final class VoiceTargetCheck {
    private let target = AcceptanceTarget()
    private let desktop = MacDesktop()
    private var panel: NSPanel?
    private var deactivation: NSObjectProtocol?
    private var started = false
    private var closed = false

    init() {}

    func run() async throws {
        guard !started, !closed else { throw AssistantError("语音测试窗口仅可启动一次。") }
        started = true
        defer { close() }
        try Task.checkCancellation()
        guard NSApp != nil else { throw AssistantError("请先初始化测试应用。") }
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { throw AssistantError(MacDesktop.inputHelp) }
        // MacDesktop requires a non-key panel reference to rule out hitting
        // its own controls. This zero-sized panel never appears on screen.
        panel = NSPanel(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        desktop.panel = panel
        let child = try await target.start()
        let pid = child.pid
        deactivation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] event in
            guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier == pid else { return }
            MainActor.assumeIsolated { self?.close() }
        }
        desktop.takeover = { [weak self] in self?.close() }
        try target.validate()
        guard desktop.bindLiveTarget()?.pid == pid else { throw AssistantError("未能绑定语音测试窗口。") }

        let before = try await target.frame()
        guard before.targetPID == pid, let image = NSBitmapImageRep(data: before.jpeg),
              image.pixelsWide == 540, (310...390).contains(image.pixelsHigh) else {
            throw AssistantError("无法确认语音测试窗口尺寸或进程。")
        }
        // Target.swift places Activate's center 135 pt from the left and
        // 181 pt above the bottom. AcceptanceTarget independently checks it.
        let button = try Position(x: 135.0 / Double(image.pixelsWide), y: 1 - 181.0 / Double(image.pixelsHigh))
        let click = try target.map(.click(button))
        try await desktop.performLive(click, on: before) { [target] in try target.validate() }
        try await target.verifyClick()

        let after = try await target.frame()
        guard after.targetPID == pid else { throw AssistantError("语音测试目标已改变。") }
        let type = try target.map(.type("Sky42"))
        try await desktop.performLive(type, on: after) { [target] in try target.validate() }
        try await target.verify()
        try target.validate()
    }

    func close() {
        guard !closed else { return }
        closed = true
        if let deactivation { NSWorkspace.shared.notificationCenter.removeObserver(deactivation) }
        deactivation = nil
        desktop.takeover = nil
        desktop.panel = nil
        panel = nil
        target.close()
    }
}
