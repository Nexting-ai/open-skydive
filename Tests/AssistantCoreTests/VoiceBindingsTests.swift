import CoreGraphics
import Foundation
import Testing
@testable import AssistantCore

private func box(_ id: String, _ label: String, x: CGFloat = 64, checked: Bool? = false,
                 enabled: Bool = true, role: String = "checkbox") -> WindowItem {
    WindowItem(id: id, role: role, label: label, checked: checked, enabled: enabled,
               bounds: CGRect(x: x - 12, y: 52, width: 24, height: 24))
}

/// Only the simulated device applies state changes. Each click must pass the
/// live loop's final validation, then independently hit the displayed checkbox.
@MainActor private final class VoiceWindow: LiveDevice, WindowSource {
    var items = [box("daily", "日报"), box("weekly", "周报", x: 192)]
    var focused = true
    var switchBeforeClick = false
    var hits = [String]()
    private weak var loop: LiveLoop?

    func start() throws -> (LiveLoop, AgentAccess) {
        let loop = LiveLoop(device: self)
        self.loop = loop
        loop.start(planner: nil, live: true, automatic: true)
        let access = AgentAccess(loop: loop)
        try publish()
        try access.grant()
        return (loop, access)
    }

    private func publish() throws {
        let value = UInt8(hits.count)
        let frame = Frame(jpeg: Data([value]), bounds: CGRect(x: 0, y: 0, width: 256, height: 128), targetPID: 42)
        loop?.ingest(LiveSample(frame: frame, scene: try Scene(Array(repeating: value, count: Scene.width * Scene.height))))
    }

    func snapshot(bounds: CGRect) throws -> [WindowItem] { items }

    func verify(_ id: String, at point: CGPoint) throws {
        guard items.first(where: { $0.bounds.contains(point) })?.id == id else { throw CancellationError() }
    }

    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        if switchBeforeClick { focused = false }
        try validate()
        guard case .click(let position) = action else { throw AssistantError("Unexpected input") }
        let point = try position.point(in: frame.bounds)
        let index = try #require(items.firstIndex { $0.bounds.contains(point) })
        let item = items[index]
        hits.append(item.id)
        items[index] = box(item.id, item.label, x: item.bounds.midX, checked: !(try #require(item.checked as Bool?)))
        try publish()
    }
}

@MainActor struct VoiceBindingsTests {
    @Test func onlyExactFinalInstructionsResolveOneNominatedLabel() throws {
        let items = [box("a", "日报"), box("b", "Weekly Review"), box("c", "月报")]
        let bindings = try #require(VoiceBindings(ids: ["a", "b"], items: items))
        for (phrase, expected, checked) in [("请帮我勾选日报。", "a", true), ("取消勾选日报", "a", false),
                                             ("Please CHECK Weekly Review!", "b", true),
                                             ("Check the Weekly Review.", "b", true),
                                             ("Uncheck the Weekly Review", "b", false),
                                             ("uncheck weekly review", "b", false)] {
            #expect(VoiceBindings.accepts(phrase))
            let policy = try #require(try bindings.resolve(phrase, items: items))
            guard case .setChecked(let ids, let desired) = policy else {
                Issue.record("Expected a checkbox policy")
                continue
            }
            #expect(ids == [expected] && desired == checked)
        }
        for phrase in ["勾选", "勾选日", "不要勾选日报", "勾选日报吗", "勾选日报？", "勾选日报、月报",
                       "勾选日报然后关闭", "勾选月报", "check weekly", "check weekly review\nstop",
                       "do not check weekly review", "uncheck weekly review and exit"] {
            #expect(try bindings.resolve(phrase, items: items) == nil)
        }
    }

    @Test func expiryIsAbsoluteAndCannotBeExtendedByUse() throws {
        let start = ContinuousClock.now
        let items = [box("a", "日报")]
        let bindings = try #require(VoiceBindings(ids: ["a"], items: items, now: start))
        let expiry = start + VoiceBindings.lifetime
        #expect(try bindings.resolve("勾选日报", items: items, now: expiry - .milliseconds(1)) != nil)
        #expect(bindings.recognizes("取消勾选日报", now: start))
        #expect(!bindings.recognizes("勾选月报", now: start))
        #expect(!bindings.recognizes("勾选日报", now: expiry))
        #expect(try bindings.resolve("勾选日报", items: items, now: expiry) == nil)
        #expect(try bindings.resolve("取消勾选日报", items: items, now: expiry + .seconds(1)) == nil)
    }

    @Test func ambiguousReplacedAndIneligibleControlsFailClosed() throws {
        let original = box("a", "Daily")
        let bindings = try #require(VoiceBindings(ids: ["a"], items: [original]))
        let bad: [[WindowItem]] = [
            [], [box("b", "Daily")], [original, box("b", " DAILY ")], [original, box("b", "The Daily")], [original, box("a", "Other")],
            [box("a", "Daily", checked: nil)], [box("a", "Daily", enabled: false)], [box("a", "Daily", role: "button")]
        ]
        for items in bad {
            #expect(VoiceBindings(ids: ["a"], items: items) == nil)
            #expect(throws: AssistantError.self) { try bindings.resolve("check daily", items: items) }
        }
        #expect(throws: AssistantError.self) { try bindings.resolve("check daily", items: [box("a", "Renamed")]) }
        #expect(try bindings.resolve("check new", items: [original, box("new", "New")]) == nil)
        #expect(VoiceBindings(ids: ["a", "a"], items: [original]) == nil)
        #expect(VoiceBindings(ids: ["a"], items: [box("a", "Daily, Weekly")]) == nil)
        let tooMany = (0...VoiceBindings.limit).map { box("id-\($0)", "Name \($0)") }
        #expect(VoiceBindings(ids: tooMany.map(\.id), items: tooMany) == nil)
    }

    @Test func nominationsRequireThisWindowsCurrentUnusedTicket() throws {
        let first = VoiceWindow(), other = VoiceWindow()
        let (loop, access) = try first.start()
        defer { loop.stop() }
        let (otherLoop, otherAccess) = try other.start()
        defer { otherLoop.stop() }
        let old = try access.observe(items: first.items)
        let current = try access.observe(items: first.items)
        let foreign = try otherAccess.observe(items: other.items)
        #expect(access.bindings(id: old.id, ids: ["daily"]) == nil)
        #expect(access.bindings(id: foreign.id, ids: ["daily"]) == nil)
        #expect(access.bindings(id: current.id, ids: ["new"]) == nil)
        #expect(access.bindings(id: current.id, ids: ["daily"]) != nil)
        loop.userTookOver()
        #expect(access.bindings(id: current.id, ids: ["daily"]) == nil)
    }

    @Test func continuationFollowsOriginalIdentityAndVerifiesActualState() async throws {
        let window = VoiceWindow()
        let (loop, access) = try window.start()
        defer { loop.stop() }
        let first = try access.observe(items: window.items)
        let bindings = try #require(access.bindings(id: first.id, ids: ["weekly"]))
        _ = try await access.perform(id: first.id, policy: .setChecked(["daily"], true), source: window)
        #expect(access.bindings(id: first.id, ids: ["weekly"]) == nil)
        window.items = [box("weekly", "周报", x: 128), box("daily", "日报", checked: true)]
        for _ in 0..<2 {
            let current = try access.observe(items: window.items)
            let policy = try #require(try bindings.resolve("勾选周报", items: window.items))
            _ = try await access.perform(id: current.id, policy: policy, source: window)
        }
        #expect(window.hits == ["daily", "weekly"])
        #expect(window.items.allSatisfy { $0.checked == true })
        #expect(loop.history.count == 2)
    }

    @Test func windowSwitchAndRepeatedPointBlockTheNextInput() async throws {
        for switchWindow in [true, false] {
            let window = VoiceWindow()
            let (loop, access) = try window.start()
            defer { loop.stop() }
            let first = try access.observe(items: window.items)
            let bindings = try #require(access.bindings(id: first.id, ids: ["weekly"]))
            _ = try await access.perform(id: first.id, policy: .setChecked(["daily"], true), source: window)
            window.switchBeforeClick = switchWindow
            if !switchWindow {
                window.items = [box("weekly", "周报"), box("daily", "日报", x: 192, checked: true)]
            }
            let current = try access.observe(items: window.items)
            let policy = try #require(try bindings.resolve("勾选周报", items: window.items))
            await #expect(throws: AssistantError.self) {
                try await access.perform(id: current.id, policy: policy, source: window) {
                    guard window.focused else { throw CancellationError() }
                }
            }
            #expect(window.focused == !switchWindow)
            #expect(window.hits == ["daily"])
        }
    }
}
