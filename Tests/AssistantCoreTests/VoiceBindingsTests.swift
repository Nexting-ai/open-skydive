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

    @Test func aSingleExplicitStateAppliesToTheWholeListInSpokenOrder() throws {
        let start = ContinuousClock.now
        let items = [box("a", "日报"), box("b", "周报"), box("c", "月报"), box("d", "Daily"),
                     box("e", "Weekly"), box("f", "Monthly"), box("g", "Yearly"), box("h", "Candy")]
        let bindings = try #require(VoiceBindings(ids: items.map(\.id), items: items, now: start))
        for (phrase, expected, checked) in [
            ("请勾选日报、周报和月报。", ["a", "b", "c"], true),
            ("取消勾选月报，日报", ["c", "a"], false),
            ("Uncheck Daily, Weekly and Monthly", ["d", "e", "f"], false),
            ("Please check the Weekly and the Daily!", ["e", "d"], true),
            ("Check Candy, Daily, Weekly, Monthly, and Yearly.", ["h", "d", "e", "f", "g"], true)
        ] {
            #expect(VoiceBindings.accepts(phrase))
            #expect(bindings.recognizes(phrase, now: start))
            let policy = try #require(try bindings.resolve(phrase, items: items.reversed(), now: start))
            guard case .setChecked(let ids, let desired) = policy else {
                Issue.record("Expected a single checkbox policy")
                continue
            }
            #expect(ids == expected && desired == checked)
            #expect(try bindings.resolve(phrase, items: items, now: start + VoiceBindings.lifetime) == nil)
        }
        for phrase in ["勾选日报和日报", "勾选日报、、周报", "勾选日报、周报、", "勾选日报和",
                       "Check the Daily and DAILY", "Check Daily, Weekly, Monthly, Yearly, Candy, 日报",
                       "Uncheck Daily,,Weekly", "Check Daily and Weekly?", "Check Daily\nand Weekly"] {
            #expect(!VoiceBindings.accepts(phrase))
            #expect(try bindings.resolve(phrase, items: items) == nil)
        }
    }

    @Test func groupDetectionDoesNotWidenSingleCheckOrAcceptUnrelatedClauses() {
        for phrase in ["Check Daily and Weekly", "Uncheck Daily, Weekly and Monthly", "勾选日报、周报"] {
            #expect(VoiceBindings.acceptsGroup(phrase))
        }
        for phrase in ["check my code", "check the weekly report", "勾选日报", "check my code and fix it",
                       "check daily and close the window", "勾选日报，然后关闭", "勾选日报、打开浏览器"] {
            #expect(!VoiceBindings.acceptsGroup(phrase))
        }
    }

    @Test func noSubsetOrSecondInstructionCanBecomeAList() throws {
        // A window can expose misleading names. A match alone cannot authorize a second command.
        let labels = ["日报", "周报", "取消勾选周报", "不要周报", "周报吗", "如果需要", "然后退出",
                      "Daily", "Weekly", "Uncheck Weekly", "Not Weekly", "If Ready", "Exit"]
        let items = labels.enumerated().map { box(String($0.offset), $0.element) }
        let bindings = try #require(VoiceBindings(ids: items.map(\.id), items: items + [box("x", "月报")]))
        for phrase in ["勾选日报、月报", "勾选日报、周报和不存在的选项", "勾选日报、取消勾选周报",
                       "勾选日报，不要周报", "勾选日报和周报吗", "勾选日报，如果需要", "勾选日报，然后退出",
                       "Check Daily and uncheck Weekly", "Check Daily, not Weekly", "Check Daily if ready",
                       "Check Daily, if ready", "Check Daily and exit", "Check Daily and Next"] {
            #expect(!bindings.recognizes(phrase))
            #expect(try bindings.resolve(phrase, items: items) == nil)
        }
    }

    @Test func compoundLabelsAndChangedTargetsBlockTheEntireList() throws {
        let items = [box("a", "Daily"), box("b", "Weekly"), box("c", "Monthly")]
        let phrase = "Check Daily, Weekly and Monthly"
        let bindings = try #require(VoiceBindings(ids: items.map(\.id), items: items))
        for changed in [Array(items.prefix(2)), items + [box("x", "Monthly")], items + [box("c", "Other")],
                        items + [box("x", "The Weekly and Monthly")], items + [box("x", "Daily, Weekly")],
                        [items[0], items[1], box("x", "Monthly")], [items[0], items[1], box("c", "Monthly", enabled: false)]] {
            #expect(throws: AssistantError.self) { try bindings.resolve(phrase, items: changed) }
        }
        for (first, second, compound, command) in [("日报", "周报", "日报和周报", "勾选日报和周报"),
                                                   ("Daily", "Weekly", "Daily and Weekly", "Check Daily and Weekly")] {
            let rows = [box("a", first), box("b", second), box("x", compound)]
            for ids in [["x"], ["a", "b"], ["a", "b", "x"]] {
                let plan = try #require(VoiceBindings(ids: ids, items: rows))
                #expect(!plan.recognizes(command))
                #expect(try plan.resolve(command, items: rows) == nil)
            }
        }
    }

    @Test func listExecutionSkipsSatisfiedStatesAndVerifiesTheRemainder() async throws {
        let window = VoiceWindow()
        window.items = [box("daily", "日报", x: 40), box("weekly", "周报", x: 120, checked: true),
                        box("monthly", "月报", x: 200)]
        let (loop, access) = try window.start()
        defer { loop.stop() }
        let frame = try access.observe(items: window.items)
        let plan = try #require(access.bindings(id: frame.id, ids: window.items.map(\.id)))
        let policy = try #require(try plan.resolve("勾选日报、周报和月报", items: window.items))
        var before = [Bool]()
        _ = try await access.perform(id: frame.id, policy: policy, source: window, checkedInputs: { before = $0 })
        #expect(before == [false, true, false])
        let another = try access.observe(items: window.items)
        _ = try await access.perform(id: another.id, policy: policy, source: window, checkedInputs: { before = $0 })
        #expect(before == [true, true, true])
        #expect(window.hits == ["daily", "monthly"])
        #expect(window.items.allSatisfy { $0.checked == true })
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

@Test func strategyNeverExpandsVerbOrObservation() throws {
    let items = [box("d", "日报"), box("w", "周报"), box("x", "其他")]
    let plan = try VoiceStrategy.parse(["check":["d","w"], "uncheck":["w"]])
    let start = ContinuousClock.now
    let active = try #require(VoiceBindings(strategy: plan, items: items, now: start))
    #expect(active.fastCommand("勾选日报。"))
    #expect(active.fastCommand("取消勾选周报"))
    #expect(!active.fastCommand("勾选日报和周报"))
    #expect(!active.fastCommand("勾选日报，不对，改成周报"))
    #expect(!active.fastCommand("勾选日报吗？"))
    #expect(!active.fastCommand("勾选日报", now: start + .seconds(45)))
    #expect(try active.resolve("取消勾选日报", items: items) == nil)
    #expect(try active.resolve("取消勾选日报和周报", items: items) == nil)
    #expect(try active.resolve("勾选其他", items: items) == nil)
    guard case .setChecked(let ids, true) = try active.resolve("勾选日报，不对，改成周报", items: items) else {
        Issue.record("Expected corrected strategy target")
        return
    }
    #expect(ids == ["w"])
    #expect(throws: AssistantError.self) {
        try active.resolve("勾选日报", items: [box("new", "日报")])
    }
    #expect(throws: AssistantError.self) {
        try active.resolve("勾选日报", items: items + [box("new", "日报归档")])
    }
    let ambiguous = try #require(VoiceBindings(strategy: plan, items: items + [box("long", "日报归档", enabled: false)]))
    #expect(!ambiguous.fastCommand("勾选日报"))
    #expect(ambiguous.fastCommand("勾选周报"))
    #expect(VoiceBindings(ids: ["w"], items: items)?.fastCommand("勾选周报") == false)
}

@Test func rejectsInvalidVoiceStrategies() throws {
    let invalid: [[String: Any]] = [
        ["check": ["a"], "uncheck": [], "script": "no"],
        ["check": ["a"]], ["check": [], "uncheck": []],
        ["check": ["a","a"], "uncheck": []],
        ["check": ["a"], "uncheck": [1]], ["check": [""], "uncheck": []],
        ["check": (1...16).map(String.init), "uncheck": ["17"]]
    ]
    for value in invalid {
        #expect(throws: AssistantError.self) { try VoiceStrategy.parse(value) }
    }
    let plan = VoiceStrategy(check: ["a"], uncheck: [])
    #expect(VoiceBindings(strategy: plan, items: [box("a", "日报", enabled: false)]) == nil)
    #expect(VoiceBindings(strategy: plan, items: [box("a", "日报"), box("b", "日报")]) == nil)
    #expect(VoiceBindings(strategy: plan, items: [box("a", "日报", role: "button")]) == nil)
}

@MainActor @Test func strategyRequiresLiveTicketAndGrant() throws {
    let window = VoiceWindow()
    let (loop, access) = try window.start()
    defer { loop.stop() }
    let shot = try access.observe(items: window.items)
    let plan = VoiceStrategy(check: ["daily"], uncheck: [])
    #expect(access.bindings(id: "old", strategy: plan) == nil)
    #expect(access.bindings(id: shot.id, strategy: plan)?.fastCommand("勾选日报") == true)
    _ = try access.observe(items: window.items)
    #expect(access.bindings(id: shot.id, strategy: plan) == nil)
    #expect(window.hits.isEmpty)
}

@MainActor struct VoiceCorrectionTests {
    private func bindings(_ window: VoiceWindow, canUncheck: Bool = true,
                          now: ContinuousClock.Instant = .now) throws -> VoiceBindings {
        let ids = ["daily", "weekly"]
        return try #require(VoiceBindings(strategy: VoiceStrategy(check: ids, uncheck: canUncheck ? ids : []),
                                          items: window.items, now: now))
    }

    @Test func explicitCorrectionInheritsExactlyOneRecentVerb() throws {
        let start = ContinuousClock.now
        let window = VoiceWindow()
        let plan = try bindings(window, now: start)
        let endpoint = try #require(plan.endpoint)
        let prior = try #require(VoiceCorrection(previous: "请帮我勾选日报。", now: start))
        for text in ["不对，改成周报", "改成周报。", "不对。 改为周报！", " 换成 周报 ", "改成勾选周报"] {
            #expect(prior.replacement(text, endpoint: endpoint, now: start) == "勾选周报")
        }
        for text in ["周报", "不对", "改成", "改成日报", "改成周", "不要改成周报", "改成周报吗？", "改成周报再发送",
                     "改成周报还是日报", "周报，改成日报", "改成周报和日报", "改成取消勾选周报", "改成周报\n"] {
            #expect(prior.replacement(text, endpoint: endpoint, now: start) == nil)
        }
        for previous in ["日报", "勾选日报、周报", "勾选日报，不对，改成周报", "勾选日报吗？", "不要勾选日报"] {
            #expect(VoiceCorrection(previous: previous) == nil)
        }
        #expect(prior.replacement("改成周报", endpoint: endpoint, now: start - .seconds(1)) == nil)
        #expect(prior.replacement("改成周报", endpoint: endpoint, now: start + VoiceCorrection.lifetime) == nil)
        let negative = try #require(VoiceCorrection(previous: "取消勾选日报"))
        #expect(negative.replacement("改成周报", endpoint: endpoint) == "取消勾选周报")
        #expect(negative.replacement("改成勾选周报", endpoint: endpoint) == nil)
        let checkOnly = try #require(try bindings(window, canUncheck: false).endpoint)
        #expect(negative.replacement("改成周报", endpoint: checkOnly) == nil)
    }

    @Test func cancelledNeedsCleanStateAndTwoUniqueLiveNames() async throws {
        let window = VoiceWindow()
        let plan = try bindings(window, canUncheck: false)
        let prior = try #require(VoiceCorrection(previous: "勾选日报"))
        let changed = [box("daily", "日报", checked: true), window.items[1]]
        for items in [changed, [window.items[0]], window.items + [box("new", "周报归档")],
                      [window.items[0], box("new", "周报")], window.items + [box("new", "日报")]] {
            #expect(throws: (any Error).self) {
                try prior.resolve("改成周报", effect: .cancelled, bindings: plan, items: items)
            }
        }
        #expect(throws: CancellationError.self) {
            try prior.resolve("改成周报", effect: .uncertain, bindings: plan, items: window.items)
        }
        let stale = try bindings(window, now: .now - VoiceBindings.lifetime)
        #expect(throws: CancellationError.self) {
            try prior.resolve("改成周报", effect: .cancelled, bindings: stale, items: window.items)
        }
        let (loop, access) = try window.start()
        defer { loop.stop() }
        let correction = try await VoiceDesktopTurn.performCorrection("改成周报", previous: prior,
            effect: .cancelled, bindings: plan, access: access, source: window,
            rows: { window.items }, validate: { try plan.validate($0, items: window.items) })
        #expect(correction.plan.restore == nil)
        #expect(correction.receipt.verifiedIDs == ["weekly"])
        #expect(window.hits == ["weekly"])
    }

    @Test func restoreOnlyOurVerifiedChangeAndReacquireTheMovedTarget() async throws {
        for existing in [true, false] {
            let window = VoiceWindow()
            window.items[0] = box("daily", "日报", checked: existing)
            let plan = try bindings(window, canUncheck: !existing)
            let prior = try #require(VoiceCorrection(previous: "勾选日报"))
            let (initialLoop, initialAccess) = try window.start()
            let receipt = try #require(try await VoiceDesktopTurn.perform(prior.previous, bindings: plan,
                rows: window.items, access: initialAccess, source: window, validate: {}))
            initialLoop.stop()
            // The second utterance must acquire its own desktop grant.
            let (loop, access) = try window.start()
            defer { loop.stop() }
            let result = try await VoiceDesktopTurn.performCorrection("不对，改成周报", previous: prior,
                effect: .verified(receipt), bindings: plan, access: access, source: window, rows: {
                    if window.hits.count == 2 { window.items[1] = box("weekly", "周报", x: 120) }
                    return window.items
                }, validate: { try plan.validate($0, items: window.items) })
            #expect(result.restored?.verifiedIDs == (existing ? nil : ["daily"]))
            #expect(result.plan.restore == (existing ? nil : "取消勾选日报"))
            #expect(result.receipt.verifiedIDs == ["weekly"])
            #expect(window.hits == (existing ? ["weekly"] : ["daily", "daily", "weekly"]))
            #expect(window.items.map(\.checked) == [existing, true])
        }
    }

    @Test func inverseNeedsExplicitPermissionAndMatchingEvidenceBeforeAnyInput() async throws {
        let window = VoiceWindow()
        let plan = try bindings(window)
        let (loop, access) = try window.start()
        defer { loop.stop() }
        let prior = try #require(VoiceCorrection(previous: "勾选日报"))
        let receipt = try #require(try await VoiceDesktopTurn.perform(prior.previous, bindings: plan,
            rows: window.items, access: access, source: window, validate: {}))
        let restricted = try bindings(window, canUncheck: false)
        #expect(throws: CancellationError.self) {
            try prior.resolve("改成周报", effect: .verified(receipt), bindings: restricted, items: window.items)
        }
        let other = try #require(VoiceCorrection(previous: "勾选周报"))
        let both = [window.items[0], box("weekly", "周报", checked: true)]
        #expect(throws: CancellationError.self) {
            try other.resolve("改成日报", effect: .verified(receipt), bindings: plan, items: both)
        }
        window.items[0] = box("daily", "日报", checked: false)
        #expect(throws: CancellationError.self) {
            try prior.resolve("改成周报", effect: .verified(receipt), bindings: plan, items: window.items)
        }
        #expect(window.hits == ["daily"])
    }

    @Test func peerChangingWhileDeviceWaitsStopsBothActions() async throws {
        let window = VoiceWindow()
        let plan = try bindings(window)
        let prior = try #require(VoiceCorrection(previous: "勾选日报"))
        let (initialLoop, initialAccess) = try window.start()
        let receipt = try #require(try await VoiceDesktopTurn.perform(prior.previous, bindings: plan,
            rows: window.items, access: initialAccess, source: window, validate: {}))
        initialLoop.stop()
        let (loop, access) = try window.start()
        defer { loop.stop() }
        window.switchBeforeClick = true
        await #expect(throws: (any Error).self) {
            try await VoiceDesktopTurn.performCorrection("改成周报", previous: prior,
                effect: .verified(receipt), bindings: plan, access: access, source: window, rows: { window.items }) {
                    // Simulate an independent change to the replacement at dispatch.
                    // The old target itself still passes every normal check.
                    if !window.focused { window.items[1] = box("weekly", "周报", x: 192, checked: true) }
                    try plan.validate($0, items: window.items)
                }
        }
        #expect(window.items.map(\.checked) == [true, true])
        #expect(window.hits == ["daily"])
    }

    @Test func newInterruptionDuringRestorationCannotSendTheReplacement() async throws {
        let window = VoiceWindow()
        let plan = try bindings(window)
        let prior = try #require(VoiceCorrection(previous: "勾选日报"))
        let (initialLoop, initialAccess) = try window.start()
        let receipt = try #require(try await VoiceDesktopTurn.perform(prior.previous, bindings: plan,
            rows: window.items, access: initialAccess, source: window, validate: {}))
        initialLoop.stop()
        let (loop, access) = try window.start()
        defer { loop.stop() }
        await #expect(throws: (any Error).self) {
            try await VoiceDesktopTurn.performCorrection("改成周报", previous: prior,
                effect: .verified(receipt), bindings: plan, access: access, source: window, rows: { window.items }) {
                    try plan.validate($0, items: window.items)
                    guard window.hits.count < 2 else { throw CancellationError() }
                }
        }
        #expect(window.hits == ["daily", "daily"])
    }
}
