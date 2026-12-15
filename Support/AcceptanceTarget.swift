import AppKit
import AssistantCore
import Darwin
import ScreenCaptureKit

/// Only the child launched by this instance can supply a frame or a receipt.
/// The executable is built separately by Support/test-window --build-only.
@MainActor final class AcceptanceTarget {
    private let title = "OpenSkydive · 本机测试窗口"
    private let child = Process()
    private let output = Pipe()
    private var transcript = Data()
    private var window: SCWindow?
    private var display: CGDirectDisplayID = 0
    private var bounds = CGRect.zero
    private var closed = false

    init() {}

    func start() async throws -> (pid: Int32, name: String) {
        try Task.checkCancellation()
        guard !closed, child.executableURL == nil else { throw AssistantError("测试夹具仅可启动一次。") }
        guard CGPreflightScreenCaptureAccess() else { throw AssistantError("缺少测试窗口录制权限。") }
        let executable: URL
        if Bundle.main.bundleURL.pathExtension == "app" {
            executable = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/OpenSkydiveTestWindow")
        } else {
            let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            executable = root.appendingPathComponent(".build/OpenSkydiveTestWindow")
        }
        guard executable.resolvingSymlinksInPath() == executable.standardizedFileURL,
              FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw AssistantError("请先在项目根目录构建 OpenSkydiveTestWindow。")
        }
        child.executableURL = executable
        child.standardOutput = output
        child.environment = ProcessInfo.processInfo.environment.filter {
            ["HOME", "CFFIXED_USER_HOME", "TMPDIR", "LANG", "LC_ALL"].contains($0.key)
        }
        do {
            try child.run()
            let pid = child.processIdentifier
            let deadline = ContinuousClock.now + .seconds(8)
            try await Task.sleep(for: .milliseconds(650))
            if !isFrontmost, let app = NSRunningApplication(processIdentifier: pid) {
                NSApp.yieldActivation(to: app)
                _ = app.activate()
            }
            while ContinuousClock.now < deadline {
                try Task.checkCancellation()
                guard child.isRunning, pid > 0 else { throw AssistantError("测试窗口启动失败。") }
                try readReceipts()
                if transcript == Data("ready\n".utf8), isFrontmost {
                    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                    let matches = content.windows.filter {
                        $0.owningApplication?.processID == pid && $0.title == title && $0.windowLayer == 0 && $0.isOnScreen
                    }
                    if let target = matches.first {
                        display = CGMainDisplayID()
                        bounds = CGDisplayBounds(display)
                        // WindowServer reports intermediate geometry during the open animation.
                        if matches.count == 1 && target.frame.width != 540 {
                            try await Task.sleep(for: .milliseconds(90))
                            continue
                        }
                        guard matches.count == 1, target.frame.width == 540,
                              (310...390).contains(target.frame.height), bounds.contains(target.frame) else {
                            throw AssistantError("测试窗口尺寸、数量或位置不符合预期。")
                        }
                        window = target
                        try validate()
                        return (pid, target.owningApplication?.applicationName ?? "OpenSkydiveTestWindow")
                    }
                }
                try await Task.sleep(for: .milliseconds(50))
            }
            if transcript.isEmpty { throw AssistantError("测试子进程没有报告就绪。") }
            if !isFrontmost { throw AssistantError("测试窗口未获前台焦点，未发送画面。") }
            throw AssistantError("未能在前台找到本次启动的测试窗口。")
        } catch {
            close()
            throw error
        }
    }

    var isFrontmost: Bool {
        guard child.isRunning, let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier == child.processIdentifier, front.isActive, !front.isTerminated,
              !front.isHidden else { return false }
        if let path = front.executableURL {
            return path.resolvingSymlinksInPath().path == child.executableURL?.path
        }
        return true
    }

    /// Can be called synchronously between the driver's awaits and before each event.
    func validate(requireFocus: Bool = true) throws {
        try Task.checkCancellation()
        guard !closed, child.isRunning else { throw AssistantError("测试窗口已关闭。") }
        guard !requireFocus || isFrontmost else { throw AssistantError("测试窗口已失去前台焦点。") }
        guard let window, CGMainDisplayID() == display,
              CGDisplayBounds(display) == bounds, window.owningApplication?.processID == child.processIdentifier,
              let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, window.windowID) as? [[String: Any]],
              list.count == 1, let info = list.first,
              info[kCGWindowNumber as String] as? CGWindowID == window.windowID,
              info[kCGWindowOwnerPID as String] as? Int32 == child.processIdentifier,
              info[kCGWindowName as String] as? String == title,
              info[kCGWindowIsOnscreen as String] as? Bool == true,
              let geometry = info[kCGWindowBounds as String] as? NSDictionary else {
            throw AssistantError("测试窗口不可见或身份已改变，已中止。")
        }
        guard CGRect(dictionaryRepresentation: geometry as CFDictionary) == window.frame else {
            throw AssistantError("测试窗口位置变化，已中止。")
        }
    }

    /// The JPEG is window-relative. The event driver separately validates the display bounds.
    func frame(requireFocus: Bool = true) async throws -> Frame {
        try validate(requireFocus: requireFocus)
        guard let window else { throw AssistantError("测试窗口未启动。") }
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width)
        config.height = Int(window.frame.height)
        config.scalesToFit = true
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        config.capturesAudio = false
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let start = ContinuousClock.now
        let shot = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try validate(requireFocus: requireFocus)
        guard shot.width == config.width, shot.height == config.height,
              let jpeg = NSBitmapImageRep(cgImage: shot).representation(using: .jpeg, properties: [.compressionFactor: 0.90])
        else { throw AssistantError("测试窗口图像尺寸不符或无法编码。") }
        return Frame(jpeg: jpeg, bounds: bounds, displayID: display, targetPID: child.processIdentifier,
                     targetName: window.owningApplication?.applicationName ?? "OpenSkydiveTestWindow",
                     capturedAt: start)
    }

    func map(_ action: Action) throws -> Action {
        try validate()
        try readReceipts()
        guard let window else { throw AssistantError("测试窗口未启动。") }
        switch action {
        case .click(let position):
            let rect = window.frame
            let point = try position.point(in: rect)
            // Target.swift specifies button coordinates from the bottom of its content area.
            let button = CGRect(x: rect.minX + 30, y: rect.maxY - 146 - 70, width: 210, height: 70)
            guard transcript == Data("ready\n".utf8), button.insetBy(dx: 5, dy: 5).contains(point) else {
                throw AssistantError("只允许首次点击 Activate 按钮内部。")
            }
            let target = try Position(x: (point.x - bounds.minX + 0.5) / bounds.width,
                                      y: (point.y - bounds.minY + 0.5) / bounds.height)
            guard try target.point(in: bounds) == point else { throw AssistantError("测试坐标转换不一致。") }
            return .click(target)
        case .type(let value):
            guard transcript == Data("ready\nclicked\n".utf8), value == "Sky42" else {
                throw AssistantError("只允许在测试窗口确认点击后输入 Sky42。")
            }
            return action
        case .done:
            return action
        }
    }

    /// Only this child's pipe is read. poll avoids blocking the main actor while it is idle.
    private func readReceipts() throws {
        let handle = output.fileHandleForReading
        var item = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
        let count = poll(&item, 1, 0)
        if count == 0 || (count < 0 && errno == EINTR) { return }
        guard count > 0, item.revents & Int16(POLLIN) != 0 else {
            throw AssistantError("测试窗口回执通道已中断。")
        }
        transcript.append(handle.availableData)
        guard Data("ready\nclicked\nmatched\n".utf8).starts(with: transcript) else {
            throw AssistantError("测试窗口回执异常或动作重复。")
        }
    }

    func verifyClick() async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline {
            try validate()
            try readReceipts()
            if transcript == Data("ready\nclicked\n".utf8) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw AssistantError("未收到按钮回执。")
    }

    func verify() async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            try validate()
            try readReceipts()
            if transcript == Data("ready\nclicked\nmatched\n".utf8) { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw AssistantError("缺少测试子进程的 clicked 或 matched 回执。")
    }

    func close() {
        guard !closed else { return }
        closed = true
        window = nil
        if child.isRunning { child.terminate() }
        output.fileHandleForReading.closeFile()
    }
}
