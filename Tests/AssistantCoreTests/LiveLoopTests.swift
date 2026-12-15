import AppKit
import AssistantCore
import Testing

@MainActor private final class TestDevice: LiveDevice {
    var actions = [Action]()
    var written = ""
    var delay: Duration = .zero
    var apply: ((String) -> Void)?
    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        try validate()
        actions.append(action)
        if case .type(let value) = action {
            for c in value {
                try validate()
                written.append(c)
                apply?(String(c))
                try await Task.sleep(for: delay)
            }
        }
    }
}

private actor ControlledStream: StreamingPlanner {
    var inputs = [PlannerInput]()
    var pending: CheckedContinuation<Action, Never>?
    func next(_ input: PlannerInput) async throws -> Action { throw AssistantError("Not streaming") }
    func stream(_ input: PlannerInput, onDelta: @escaping @Sendable (String) async -> Void) async throws -> Action {
        inputs.append(input)
        await onDelta("{\"action\":\"type\",")
        // Deliberately ignore cancellation to simulate a late network response.
        let final = await withCheckedContinuation { pending = $0 }
        await onDelta("\"text\":\"late\"}")
        return final
    }
    func finish(_ action: Action) {
        pending?.resume(returning: action)
        pending = nil
    }
}

private struct AudioReplacement: OmniInference {
    func reply(jpeg: Data, pcm: Data?, text: String?, history: [String],
               onDelta: @escaping @Sendable (String) async -> Void) async throws -> Action {
        if let pcm, !pcm.isEmpty { return .type("replacement") }
        return .type("first instruction")
    }
}

@MainActor struct LiveLoopTests {
    private func wait(_ condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(4)
        while !(await condition()) {
            guard ContinuousClock.now < deadline else { throw AssistantError("Timed out waiting for live loop") }
            try await Task.sleep(for: .milliseconds(3))
        }
    }

    private func sample(_ id: UInt8 = 1, changed: Bool = false, age: Int = 0, pid: Int32 = 123) throws -> LiveSample {
        var pixels = [UInt8](repeating: 245, count: Scene.width * Scene.height)
        if changed {
            for row in 26...28 { for x in 46...49 { pixels[row * Scene.width + x] = 0 } }
        }
        let frame = Frame(jpeg: Data([id]), bounds: CGRect(x: 0, y: 0, width: 1024, height: 768),
                          displayID: 1, targetPID: pid, capturedAt: .now - .seconds(age))
        return LiveSample(frame: frame, scene: try Scene(pixels))
    }

    @Test func streamRequiresOneFrozenFrameAndNeverExecutesADelta() async throws {
        let device = TestDevice(), planner = ControlledStream()
        let loop = LiveLoop(device: device)
        loop.start(planner: planner, live: true)
        loop.ingest(try sample())
        loop.submit("写字")
        loop.ingest(try sample(2))
        #expect(await planner.inputs.isEmpty)
        loop.sendFrozen()
        loop.sendFrozen()
        try await wait { await planner.pending != nil }
        #expect(await planner.inputs.map(\.frame.jpeg) == [Data([1])])
        #expect(loop.firstDeltaMS != nil && loop.completionMS == nil)
        #expect(!loop.draft.isEmpty)
        loop.approve()
        #expect(device.actions.isEmpty)
        await planner.finish(.type("A"))
        try await wait { loop.phase == .proposed }
        #expect(loop.completionMS != nil)
        loop.approve()
        loop.approve()
        try await wait { loop.phase == .observing }
        loop.ingest(try sample(3))
        #expect(loop.phase == .consent)
        #expect(loop.frozen?.frame.jpeg == Data([3]))
        #expect(await planner.inputs.count == 1)
        #expect(device.written == "A")
        loop.stop()
    }

    @Test func lateNetworkCannotSupersedeNewPhrase() async throws {
        let device = TestDevice(), planner = ControlledStream()
        let loop = LiveLoop(device: device)
        loop.start(planner: planner, live: true)
        loop.ingest(try sample())
        loop.submit("first")
        loop.sendFrozen()
        try await wait { await planner.pending != nil }
        loop.hearing("换成")
        loop.heard("second")
        await planner.finish(.type("late"))
        try await Task.sleep(for: .milliseconds(20))
        #expect(loop.phase == .consent && loop.goal == "second")
        #expect(loop.draft.isEmpty && loop.proposal == nil)
        loop.approve()
        #expect(device.actions.isEmpty)
        loop.stop()
    }

    @Test func changingTargetInvalidatesClickButNotUnrelatedMinorChanges() throws {
        let device = TestDevice()
        let loop = LiveLoop(device: device)
        loop.start(planner: nil, live: true)
        let first = try sample()
        loop.ingest(first)
        let label = TextRegion(label: "搜索", box: CGRect(x: 0.2, y: 0.70, width: 0.1, height: 0.10))
        loop.submit("点击 搜索")
        loop.recognize([label, label], for: first)
        #expect(loop.proposal == nil)
        loop.recognize([label], for: first)
        loop.submit("点击 搜索")
        #expect(try loop.proposal == .click(Position(x: 0.25, y: 0.25)))
        loop.ingest(try sample(2))
        #expect(loop.phase == .proposed)
        loop.ingest(try sample(3, changed: true))
        #expect(loop.proposal == nil)
        loop.approve()
        #expect(device.actions.isEmpty)
        loop.stop()
    }

    @Test func previewPointingStaleFramesAndTargetSwitchAreInert() throws {
        let device = TestDevice()
        let loop = LiveLoop(device: device)
        loop.start(planner: nil, live: false, voiceApproval: true)
        loop.ingest(try sample())
        loop.submit("输入 A")
        loop.approve()
        #expect(!loop.voiceApproval)
        loop.start(planner: nil, live: true)
        loop.ingest(try sample(age: 31))
        loop.submit("输入 A")
        loop.approve()
        #expect(loop.phase == .ready)
        let frame = try sample(2)
        loop.ingest(frame)
        loop.recognize([TextRegion(label: "test", box: CGRect(x: 0.3, y: 0.4, width: 0.2, height: 0.1))], for: frame)
        loop.submit("指向 test")
        loop.approve()
        #expect(loop.phase == .ready)
        loop.ingest(try sample(3, pid: 456))
        #expect(!loop.active && loop.latest == nil)
        #expect(device.actions.isEmpty)
    }

    @Test func speechCanActBeforeFinalAndStopOrChangeMidTyping() async throws {
        for stop in [true, false] {
            let device = TestDevice()
            device.delay = .milliseconds(15)
            let loop = LiveLoop(device: device)
            loop.start(planner: nil, live: true, voiceApproval: true)
            loop.ingest(try sample())
            let voice = VoiceTurns(delay: .milliseconds(15), onChange: loop.hearing, onStable: loop.heard,
                                   onStop: { loop.stop() })
            let command = "输入 abcdefghijklmnop"
            voice.receive(command)
            try await wait { loop.phase == .proposed }
            #expect(device.actions.isEmpty)
            voice.receive(command + "，执行这一步")
            try await wait { device.written.count >= 2 }
            voice.receive(command + "，执行这一步，" + (stop ? "停止" : "换成输入 Z"))
            let prefix = device.written
            try await Task.sleep(for: .milliseconds(65))
            #expect(device.written == prefix && prefix.count < 16)
            if stop {
                #expect(!loop.active)
            } else {
                #expect(loop.proposal == .type("Z"))
                #expect(device.actions.count == 1)
            }
            loop.stop()
        }
    }

    @Test func pcmOnsetCancelsTypingBeforeReplacementIsReady() async throws {
        let device = TestDevice()
        device.delay = .milliseconds(80)
        let loop = LiveLoop(device: device)
        loop.start(planner: nil, live: true)
        let conversation = RealtimeConversation(loop: loop, backend: .local(AudioReplacement()))
        loop.ingest(try sample())
        conversation.consent(audio: true)
        conversation.submit("first")
        try await wait { loop.phase == .proposed }
        loop.approve()
        try await wait { !device.written.isEmpty }
        conversation.audio(Data(repeating: 16, count: 3 * 960))
        let prefix = device.written
        #expect(conversation.speaking && loop.phase == .ready && loop.proposal == nil)
        #expect(!prefix.isEmpty && prefix != "first instruction")
        conversation.audio(Data(repeating: 0, count: 17 * 960))
        try await wait { loop.phase == .proposed }
        try await Task.sleep(for: .milliseconds(120))
        #expect(loop.proposal == .type("replacement"))
        #expect(device.written == prefix && device.actions.count == 1)
        loop.stop()
        #expect(conversation.state == .closed && !conversation.audioEnabled)
    }

    @Test func takeoverCancelsAndClearsAllFrames() async throws {
        let device = TestDevice()
        device.delay = .milliseconds(20)
        let loop = LiveLoop(device: device)
        loop.start(planner: nil, live: true)
        loop.ingest(try sample())
        loop.submit("输入 1234567890")
        loop.approve()
        try await wait { device.written.count > 0 }
        loop.stop("接管")
        let written = device.written
        try await Task.sleep(for: .milliseconds(60))
        #expect(written == device.written)
        #expect(loop.latest == nil && loop.frozen == nil && !loop.live)
    }

    @Test func aChangedScreenCancelsAnUnfinishedModelStream() async throws {
        let device = TestDevice(), planner = ControlledStream()
        let loop = LiveLoop(device: device)
        loop.start(planner: planner, live: true, voiceApproval: true)
        loop.ingest(try sample())
        loop.submit("查找搜索框")
        loop.hearing("执行这一步")
        loop.heard("执行这一步")
        #expect(await planner.inputs.isEmpty)
        loop.submit("查找搜索框")
        loop.sendFrozen()
        try await wait { await planner.pending != nil }
        let black = try Scene([UInt8](repeating: 0, count: Scene.width * Scene.height))
        loop.ingest(LiveSample(frame: try sample(2).frame, scene: black))
        #expect(loop.phase == .ready && loop.draft.isEmpty)
        await planner.finish(.type("stale"))
        try await Task.sleep(for: .milliseconds(20))
        #expect(loop.proposal == nil && device.actions.isEmpty)
        loop.stop()
    }

    @Test func voiceConfirmationRequiresExplicitOptInAndAnUnmodifiedPhrase() throws {
        for allow in [false, true] {
            let device = TestDevice()
            let loop = LiveLoop(device: device)
            loop.start(planner: nil, live: true, voiceApproval: allow)
            loop.ingest(try sample())
            for phrase in allow ? ["不要执行这一步", "执行这一步？"] : ["执行这一步"] {
                loop.submit("输入 A")
                loop.hearing(phrase)
                loop.heard(phrase)
                #expect(loop.phase != .executing && loop.proposal == nil)
            }
            loop.stop()
        }
    }

    @Test func sixStepLimitSurvivesCorrectionsAndReleasesResourcesOnce() async throws {
        let device = TestDevice()
        let loop = LiveLoop(device: device)
        var releases = 0
        loop.onEnd = { releases += 1 }
        loop.start(planner: nil, live: true)
        loop.ingest(try sample())
        for index in 0..<TaskLoop.maxActions {
            loop.submit("输入 X")
            loop.approve()
            try await wait { loop.phase != .executing }
            if index + 1 < TaskLoop.maxActions { loop.ingest(try sample(UInt8(index + 2))) }
        }
        #expect(device.actions.count == 6)
        #expect(!loop.active && !loop.live && releases == 1)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE_TEST_PORT"] != nil))
    func localhostStreamIntoNativeTextView() async throws {
        let port = try #require(UInt16(ProcessInfo.processInfo.environment["LIVE_TEST_PORT"] ?? ""))
        let planner = try ChatPlanner(endpoint: "http://127.0.0.1:\(port)/v1/chat/completions", model: "fixture")
        let device = TestDevice()
        _ = NSApplication.shared
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 80))
        device.apply = { view.insertText($0, replacementRange: view.selectedRange()) }
        let loop = LiveLoop(device: device)
        loop.start(planner: planner, live: true)
        loop.ingest(try sample(42))
        loop.submit("synthetic test")
        loop.sendFrozen()
        try await wait { loop.firstDeltaMS != nil && loop.phase == .streaming }
        #expect(view.string.isEmpty)
        try await wait { loop.phase == .proposed }
        #expect(view.string.isEmpty)
        print("Loopback SSE first=\(loop.firstDeltaMS ?? -1)ms complete=\(loop.completionMS ?? -1)ms")
        loop.approve()
        try await wait { view.string == "你好 Mac" }
        loop.stop()
    }
}
