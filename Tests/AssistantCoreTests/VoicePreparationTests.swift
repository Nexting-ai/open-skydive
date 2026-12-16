import Foundation
import Testing
@testable import AssistantCore

@MainActor private final class GateDevice: LiveDevice {
    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        Issue.record("A preview may never send input")
        throw CancellationError()
    }
}

@MainActor struct VoicePreparationTests {
    @Test func onlyCheckedOutcomesAreVerified() {
        #expect(DesktopPolicy.verifiesState("set_checked"))
        #expect(DesktopPolicy.verifiesState("select_option"))
        for other in ["press", "follow", "type", "click", "unknown", nil] {
            #expect(!DesktopPolicy.verifiesState(other))
        }
    }

    private func hint(_ id: String, _ label: String) throws -> VoicePreparation.Hint {
        try #require(VoicePreparation.Hint(WindowItem(id: id, role: "checkbox", label: label, checked: false,
                                                    enabled: true, bounds: CGRect(x: 1, y: 2, width: 10, height: 10))))
    }

    @Test func aDraftIsUntrustedAndSingleUse() throws {
        let now = ContinuousClock.now
        var preview = try VoicePreparation([hint("r", "日报"), hint("s", "日程"), hint("m", "月报")], now: now)
        #expect(preview.update("勾选日") == nil)
        #expect(preview.update("勾选月") == "m")
        #expect(preview.take("勾选月报") == "m")
        #expect(preview.take("勾选月报") == nil)
        #expect(preview.update("勾选月") == "m")
        #expect(preview.take("取消勾选月报") == nil)
        #expect(preview.update("勾选日报") == "r")
        #expect(preview.take("勾选日报吗") == nil)
        #expect(preview.update("勾选日报") == "r")
        #expect(preview.update("勾选日报是什么意思") == nil)
        #expect(preview.take("勾选日报") == nil)
        #expect(preview.update("勾选日报") == "r")
        #expect(preview.take("勾选日报，不对，改成月报") == nil)
        #expect(preview.update("勾选月") == "m")
        preview.brake()
        #expect(preview.take("勾选月报") == nil)
        #expect(preview.update("勾选月") == "m")
        #expect(preview.take("勾选月报", now: now + VoiceBindings.lifetime) == nil)
        #expect(preview.update("勾选月", now: now + VoiceBindings.lifetime) == nil)
    }

    private func sample(_ pid: Int32 = 42) throws -> LiveSample {
        LiveSample(frame: Frame(jpeg: Data([1]), bounds: CGRect(x: 0, y: 0, width: 500, height: 300),
                                targetPID: pid),
                   scene: try Scene(Array(repeating: 0, count: Scene.width * Scene.height)))
    }

    @Test(arguments: [0, 60, 250]) func firstFrameIsOnTheCriticalPath(ms: Int) async throws {
        let device = GateDevice(), loop = LiveLoop(device: device)
        loop.start(planner: nil, live: true, automatic: true)
        let access = AgentAccess(loop: loop)
        defer { loop.stop() }
        let frame = try sample()
        var events = [String]()
        let start = ContinuousClock.now
        let producer = Task { @MainActor in
            if ms > 0 { try await Task.sleep(for: .milliseconds(ms)) }
            events.append("frame")
            loop.ingest(frame)
        }
        defer { producer.cancel() }
        let granted = try await VoiceDesktopTurn.open(loop: loop, target: 42, validate: {
            #expect(!access.authorized)
        }, prepare: {
            #expect(!access.authorized && loop.latest == nil)
            events.append("prepare")
        }, grant: {
            events.append("grant")
            try access.grant()
            return access
        })
        #expect(start.duration(to: .now) >= .milliseconds(ms))
        #expect(granted === access && granted.authorized)
        #expect(events.suffix(2) == ["frame", "grant"])
    }

    @Test(arguments: ["wrongPID", "revoked", "stopped", "timeout", "cancelled"])
    func noLateGrant(_ failure: String) async throws {
        let device = GateDevice(), loop = LiveLoop(device: device)
        loop.start(planner: nil, live: true, automatic: true)
        let access = AgentAccess(loop: loop)
        defer { loop.stop() }
        var valid = true
        let frame = try sample(failure == "wrongPID" ? 7 : 42)
        let awaiting = Task { @MainActor in
            try await VoiceDesktopTurn.open(loop: loop, target: 42, timeout: .milliseconds(100), validate: {
                guard valid else { throw CancellationError() }
            }, grant: {
                Issue.record("Invalid grant after \(failure)")
                try access.grant()
                return access
            })
        }
        try await Task.sleep(for: .milliseconds(5))
        if failure == "revoked" { valid = false }
        if failure == "stopped" { loop.stop() }
        if failure == "cancelled" { awaiting.cancel() }
        if failure != "timeout" { loop.ingest(frame) }
        do { _ = try await awaiting.value; Issue.record("Incorrectly accepted \(failure)") }
        catch is CancellationError {}
        #expect(!access.authorized)
    }
}

@MainActor struct VoiceFramePreparationTests {
    @Test func frameCanOnlyBeAdoptedOnce() async throws {
        var released: [Int] = []
        let prime = VoiceFramePreparation(load: { 7 }, release: { released.append($0) })
        let first = try await prime.take()
        #expect(first == 7)
        do { _ = try await prime.take(); Issue.record("frame reused") } catch is CancellationError {}
        prime.discard()
        #expect(released.isEmpty)
    }

    @Test func staleAndRevokedAcquisitionsAreNeverAdopted() async throws {
        var released: [Int] = []
        var loaded = false
        let prime = VoiceFramePreparation(load: { loaded = true; return 9 },
                                          release: { released.append($0) })
        while !loaded { await Task.yield() }
        do {
            _ = try await prime.take(now: .now + .milliseconds(241))
            Issue.record("stale frame adopted")
        } catch is CancellationError {}
        prime.discard()
        #expect(released == [9])
        let unused = VoiceFramePreparation(load: { 10 }, release: { released.append($0) })
        unused.discard()
        do { _ = try await unused.take(); Issue.record("revoked frame adopted") } catch is CancellationError {}
    }

    @Test func interruptedAcquisitionReleasesLateResource() async throws {
        var started = false
        var released = false
        var resume: CheckedContinuation<Int, Never>?
        let prime = VoiceFramePreparation(load: {
            await withCheckedContinuation { resume = $0; started = true }
        }, release: { _ in released = true })
        while !started { await Task.yield() }
        prime.discard()
        resume?.resume(returning: 10)
        for _ in 0..<100 where !released { await Task.yield() }
        #expect(released)
        do { _ = try await prime.take(); Issue.record("late frame adopted") } catch is CancellationError {}
    }
}
