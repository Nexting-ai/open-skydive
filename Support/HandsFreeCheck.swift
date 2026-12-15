import AppKit
import AVFoundation
import AssistantCore

@main @MainActor struct HandsFreeCheck {
    static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        do {
            if #available(macOS 26.0, *) { try await run() }
            else { throw AssistantError("Replay requires macOS 26.") }
        } catch {
            print("FAIL", error.localizedDescription)
            exit(1)
        }
    }

    @available(macOS 26.0, *)
    static func run() async throws {
        let claude = CommandLine.arguments.contains("--claude")
        let enabled = claude || CommandLine.arguments.contains("--codex")
        let desktop = CommandLine.arguments.contains("--test-window")
        guard !desktop || enabled else { throw AssistantError("The isolated window requires the real demo receipt.") }
        let talk = VoiceAgent(demoOnly: true), directory = AgentDirectory()
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let exe = root.appendingPathComponent(".build/OpenSkydive.app/Contents/MacOS/OpenSkydive")
        let client = enabled ? InstalledAgent.known[claude ? 1 : 0] :
            InstalledAgent(name:"ACP test", executable:root.appendingPathComponent("Support/mock-voice-acp").path, company:"Test")
        var problem = ""
        talk.onFailure = { problem = $0 }
        talk.connect(.managed(client), directory:directory, bridge:exe.path)
        defer { talk.stop() }
        func wait(_ predicate: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(65)
            while !predicate() {
                guard talk.active && ContinuousClock.now < deadline else {
                    throw AssistantError(problem.isEmpty ? "Timeout or early shutdown" : problem)
                }
                try await Task.sleep(for:.milliseconds(30))
            }
        }
        try await wait { talk.ready }
        let owner = talk.owner
        let start = ContinuousClock.now
        func stamp(_ message: String) {
            print(start.duration(to:.now),message)
        }
        stamp("voice ready · " + client.name)
        var spokenStop = false
        let fixture = VoiceTargetCheck()
        var action: Task<Void, Never>?
        var receipt = false
        defer { action?.cancel(); fixture.close() }
        let files = try ["change", "recall", "stop"].map {
            try AVAudioFile(forReading: root.appendingPathComponent(".build/talk/audio/" + $0 + ".aiff"))
        }
        let clips = enabled ? nil : SpeechClips()
        var sampleCounts = [Int]()
        try await Dictation.replay(files: files, language:"zh-CN", clips: clips, advance: { index in
            guard talk.active else { throw AssistantError(problem.isEmpty ? "Unexpected disconnect" : problem) }
            if desktop && index == 0 {
                if talk.demos == 1 && talk.submitted == 2 && talk.interrupts == 1 && action == nil {
                    action = Task { @MainActor in
                        do {
                            try await fixture.run()
                            receipt = true
                            stamp("isolated fixed action receipt · clicked → matched Sky42")
                        } catch { problem = error.localizedDescription }
                    }
                }
                if !problem.isEmpty { throw AssistantError(problem) }
                if action != nil && !receipt { return false }
            }
            guard !talk.inFlight, talk.completed > index else { return false }
            if index == 0 {
                stamp("completed \(talk.completed), submitted \(talk.submitted), interrupts \(talk.interrupts), demo receipts \(talk.demos)")
                guard talk.submitted == 2, talk.interrupts == 1, talk.completed == 1,
                      talk.answer.contains("Sky42"), !enabled || talk.demos == 1 else {
                    throw AssistantError("Old response, missing tool receipt or incorrect answer.")
                }
            } else if index == 1 {
                guard talk.owner == owner, talk.answer.contains("Sky42"), talk.submitted == 3,
                      !enabled || talk.demos == 1 else { throw AssistantError("Lost the session or repeated the tool.") }
                stamp("same session recalled Sky42")
            } else { throw AssistantError("Unexpected extra command") }
            return true
        }, onSpeechBegan:{
                stamp("speech onset")
                let before = talk.interrupts
                talk.speechBegan()
                if talk.interrupts > before { stamp("interrupt requested") }
            }, onChange: { text in talk.change(text) }, onStable:{ text in
                if let clips { sampleCounts.append((clips.current?.count ?? 0) / 2) }
                stamp("stable " + text)
                talk.stable(text)
            }, onStop:{
                action?.cancel()
                fixture.close()
                spokenStop = true
                stamp("spoken stop")
                talk.stop()
            })
        if let clips {
            stamp("Final 24 kHz clip sizes in samples: " + String(describing: sampleCounts))
            guard clips.current == nil, sampleCounts.count == 3, sampleCounts.allSatisfy({ $0 > 0 }),
                  sampleCounts[1] > sampleCounts[0], sampleCounts[1] > sampleCounts[2] else {
                throw AssistantError("Missing, stale or mismatched final audio clip")
            }
        }
        guard spokenStop && !talk.active && talk.completed == 2 else { throw AssistantError("Wrong stop boundary") }
        guard !desktop || receipt else { throw AssistantError("Missing test window receipt") }
        talk.stable("late event")
        guard spokenStop && !talk.active && talk.submitted == 3 else { throw AssistantError("stop failed") }
        stamp("PASS speech → interrupt → corrected result → recall → spoken stop")
    }
}
