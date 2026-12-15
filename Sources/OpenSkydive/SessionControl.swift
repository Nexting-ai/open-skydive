import AppKit
import AssistantCore

/// A partial transcript can warm the capture stream but cannot issue input.
/// The microphone owner supplies a stable command and the original destination.
@MainActor final class SessionControl {
    private var stream: LiveSession?
    private let desktop: MacDesktop
    private var executor: SessionExecutor?
    private var target: NSRunningApplication?
    private var expiry: Task<Void, Never>?

    init(desktop: MacDesktop) {
        self.desktop = desktop
    }

    func prepare(_ session: LocalSession, target app: NSRunningApplication) {
        guard executor == nil, app.isActive, !app.isTerminated, !app.isHidden,
              desktop.bindLiveTarget()?.pid == app.processIdentifier else { return }
        target = app
        let stream = LiveSession(desktop: desktop)
        stream.stopOnTakeover = true
        self.stream = stream
        stream.start(planner: nil, live: true, voiceApproval: false, automatic: true, agent: true)
        executor = SessionExecutor(session: session, loop: stream.loop, pid: app.processIdentifier)
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            self?.stream?.loop.stop(L("Session expired."))
        }
    }

    func execute(_ command: SessionAction, session: LocalSession, target app: NSRunningApplication) async throws -> Int {
        try Task.checkCancellation()
        prepare(session, target: app)
        expiry?.cancel()
        guard let executor, target == app, app.isActive, !app.isTerminated, !app.isHidden else {
            stop()
            throw AssistantError(L("Display or target app changed. Stopped."))
        }
        defer { if self.executor === executor { stop() } }
        return try await executor.execute(command, in: session)
    }

    func stop() {
        expiry?.cancel()
        expiry = nil
        executor?.stop()
        executor = nil
        stream = nil
        target = nil
    }
}
