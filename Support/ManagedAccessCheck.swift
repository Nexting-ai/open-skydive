import AppKit
import AssistantCore

extension BarCheck {
    @MainActor static func managedAccess(_ bar: BarController) async throws {
        let target = AcceptanceTarget()
        let talk = bar.talk
        let directory = bar.settings.directory
        defer { talk.stop(); target.close() }
        let child = try await target.start()
        let fixture = URL(fileURLWithPath:"Support/mock-desktop-acp").path
        let client = InstalledAgent(name:"Local test",executable:fixture,company:"Test")
        talk.targetProvider = { NSRunningApplication(processIdentifier:child.pid) }
        var error = ""
        talk.onFailure = { error = $0 }
        talk.connect(.managed(client), directory:directory)
        func wait(_ check: () -> Bool) async throws {
            let end = ContinuousClock.now + .seconds(12)
            while !check() {
                try target.validate()
                if !talk.active || ContinuousClock.now > end {
                    throw AssistantError("Fixture timeout: " + error + talk.status + talk.desktopMessage + talk.answer)
                }
                if let token = talk.answer.split(separator:" ").first, let pid = Int32(token),
                   let peer = AgentDirectory.request(pid) {
                    directory.sync([peer])
                    talk.checkConnection()
                }
                try await Task.sleep(for:.milliseconds(35))
            }
        }
        try await wait { talk.ready }
        precondition(!talk.desktopAllowed)
        let before = try await target.frame()
        guard let image = NSBitmapImageRep(data:before.jpeg),
              case .click(let pos) = try target.map(.click(Position(x:135.0/Double(image.pixelsWide), y:1-181.0/Double(image.pixelsHigh))))
        else { throw AssistantError("Unknown test window") }
        let clock = ContinuousClock.now
        talk.setDesktopAllowed(true)
        guard talk.desktopAllowed else { throw AssistantError(talk.desktopMessage) }
        talk.stable("\(child.pid) click \(pos.x) \(pos.y)")
        try await wait { talk.completed == 1 }
        guard talk.answer.hasSuffix(" receipt") else { throw AssistantError(talk.answer + talk.desktopMessage) }
        try await target.verifyClick()
        print("First request → click", clock.duration(to:.now))
        _ = try target.map(.type("Sky42"))
        talk.stable("\(child.pid) type")
        try await wait { talk.completed == 2 }
        guard talk.answer.hasSuffix(" receipt") else { throw AssistantError(talk.answer + talk.desktopMessage) }
        try await target.verify()
        print("Single grant → second task typed Sky42", clock.duration(to:.now))
        talk.setDesktopAllowed(false)
        talk.stable("deny")
        try await wait { talk.desktopPending }
        guard let peer = directory.busy.first, !peer.shared, !peer.control else { throw AssistantError("Unexpected access") }
        directory.revoke(peer)
        try await wait { talk.completed == 3 }
        talk.stop()
        precondition(!talk.desktopAllowed)
        print("PASS managed consent · two starts · receipts · stale ID rejected · access blocked after revocation")
    }
}
