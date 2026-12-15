import Foundation
import Testing
@testable import AssistantCore

@MainActor struct DesktopJobsTests {
    // An application may ignore cancellation while returning the result of
    // an already issued action. Keep that interval deterministic.
    @MainActor private final class Device {
        var issued: [String] = []
        var blocked: CheckedContinuation<Void, Never>?
        func delayedAction() async -> String {
            issued.append("first")
            await withCheckedContinuation { blocked = $0 }
            if !Task.isCancelled { issued.append("second") }
            return "late success"
        }
        func release() {
            blocked?.resume()
            blocked = nil
        }
    }

    private func eventually(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() && .now < deadline { await Task.yield() }
        try #require(condition())
    }

    @Test(arguments: [500, 200, 100, 50])
    func correctionAfterFirstInput(delayMS: Int) async throws {
        let jobs = DesktopJobs(), device = Device()
        let old = try jobs.start(frame: "old") { await device.delayedAction() }
        defer { device.release() }
        try await eventually { device.blocked != nil }
        try await Task.sleep(for: .milliseconds(delayMS))
        jobs.cancel()
        let receipt = try await jobs.wait(old, timeout: .zero)
        #expect(receipt.state == .cancelled)
        #expect(receipt.detail.contains("cannot be undone"))
        #expect(jobs.busy)
        #expect(throws: AssistantError.self) { try jobs.start(frame: "new") { "overlap" } }
        device.release()
        try await eventually { !jobs.busy }
        #expect(jobs.receipt(old)?.state == .cancelled)
        #expect(device.issued == ["first"])
        #expect(throws: AssistantError.self) { try jobs.start(frame: "old") { "replay" } }
        let replacement = try jobs.start(frame: "new") {
            device.issued.append("corrected")
            return "corrected state"
        }
        let answer = try await jobs.wait(replacement, timeout: .seconds(1))
        #expect(answer.state == .verified && answer.detail == "corrected state")
        #expect(device.issued == ["first", "corrected"])
        #expect(jobs.receipt(old)?.state == .cancelled)
        #expect(!jobs.busy)
    }

    @Test func cancellationBeforeDispatchPreventsInput() async throws {
        let jobs = DesktopJobs(), device = Device()
        let frame = "F9E6A376-3BFF-46C8-89D2-E6A1D6CB9BC8"
        let id = try jobs.start(frame: frame) {
            device.issued.append("unexpected")
            return "unexpected"
        }
        jobs.cancel()
        jobs.cancel()
        try await eventually { !jobs.busy }
        #expect(device.issued.isEmpty)
        #expect(jobs.receipt(id)?.state == .cancelled)
        #expect(throws: AssistantError.self) { try jobs.start(frame: frame.lowercased()) { "replay" } }
    }

    @Test func timeoutsAndCancelledReadersLeaveTheWriterAlone() async throws {
        let jobs = DesktopJobs(), device = Device()
        let id = try jobs.start(frame: "a") { await device.delayedAction() }
        defer { device.release() }
        try await eventually { device.blocked != nil }
        let unknown = UUID()
        #expect(jobs.receipt(unknown) == nil)
        await #expect(throws: AssistantError.self) { try await jobs.wait(unknown, timeout: .seconds(1)) }
        await #expect(throws: AssistantError.self) { try await jobs.wait(id, timeout: .milliseconds(10)) }
        let reader = Task { try await jobs.wait(id, timeout: .seconds(1)) }
        await Task.yield()
        reader.cancel()
        await #expect(throws: CancellationError.self) { try await reader.value }
        #expect(jobs.busy && jobs.receipt(id)?.state == .pending)
        let other = Task { try await jobs.wait(id, timeout: .seconds(1)) }
        device.release()
        let outcome = try await jobs.wait(id, timeout: .seconds(1))
        let observed = try await other.value
        #expect(outcome.state == .verified && observed.state == .verified)
        #expect(device.issued == ["first", "second"])
        jobs.cancel()
        #expect(jobs.receipt(id)?.state == .verified)
        #expect(throws: AssistantError.self) { try jobs.start(frame: "a") { "replay" } }
    }

    @Test func invalidationHidesReceiptsButKeepsWriterLock() async throws {
        let jobs = DesktopJobs(), device = Device()
        let id = try jobs.start(frame: "a") { await device.delayedAction() }
        defer { device.release() }
        try await eventually { device.blocked != nil }
        jobs.invalidate()
        #expect(jobs.busy && jobs.receipt(id) == nil)
        #expect(throws: AssistantError.self) { try jobs.start(frame: "b") { "overlap" } }
        device.release()
        try await eventually { !jobs.busy }
        #expect(jobs.receipt(id) == nil)
        #expect(device.issued == ["first"])
        let fresh = try jobs.start(frame: "b") { "fresh" }
        #expect(fresh != id)
        let result = try await jobs.wait(fresh, timeout: .seconds(1))
        #expect(result.state == .verified)
        #expect(jobs.receipt(id) == nil)
    }

    @Test func failuresConsumeFramesAndHistoryIsBounded() async throws {
        let jobs = DesktopJobs(), device = Device()
        for invalid in ["", " ", "two\nlines", String(repeating: "a", count: 129)] {
            #expect(throws: AssistantError.self) { try jobs.start(frame: invalid) { "invalid" } }
        }
        let id = try jobs.start(frame: "a") {
            device.issued.append("one")
            throw AssistantError("private diagnostic")
        }
        let failure = try await jobs.wait(id, timeout: .seconds(1))
        #expect(failure.state == .failed && !failure.detail.contains("private diagnostic"))
        #expect(throws: AssistantError.self) { try jobs.start(frame: "a") { "retry" } }
        #expect(device.issued == ["one"])
        for index in 1..<64 {
            let next = try jobs.start(frame: String(index)) { "verified" }
            _ = try await jobs.wait(next, timeout: .seconds(1))
        }
        #expect(throws: AssistantError.self) { try jobs.start(frame: "overflow") { "unexpected" } }
        #expect(jobs.receipt(id)?.state == .failed)
        jobs.invalidate()
        #expect(jobs.receipt(id) == nil)
        let new = try jobs.start(frame: "fresh") { "valid" }
        _ = try await jobs.wait(new, timeout: .seconds(1))
    }
}
