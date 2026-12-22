import CoreGraphics
import Foundation
import Testing
@testable import AssistantCore

private func control(_ id: String, x: CGFloat, checked: Bool? = false, enabled: Bool = true,
                     role: String = "checkbox", label: String = "Option") -> WindowItem {
    WindowItem(id: id, role: role, label: label, checked: checked, enabled: enabled,
               bounds: CGRect(x: x - 10, y: 90, width: 20, height: 20))
}

/// The device resolves the actual click against its current layout independently of the policy.
@MainActor private final class PolicyBoard: LiveDevice, WindowSource {
    let display = CGRect(x: -128, y: 36, width: 512, height: 256)
    weak var loop: LiveLoop?
    var rows: [WindowItem]
    var clicks: [String] = []
    var points: [CGPoint] = []
    var verified: [String] = []
    var beforeValidation: ((PolicyBoard) -> Void)?
    var afterClick: ((PolicyBoard) -> Void)?
    var duringScan: ((PolicyBoard) -> Void)?
    var suspendBeforeValidation = false
    var queued: CheckedContinuation<Void, Never>?

    init(_ rows: [WindowItem]) { self.rows = rows }

    func start(click: Bool = true) throws -> (LiveLoop, AgentAccess, String) {
        let loop = LiveLoop(device: self)
        self.loop = loop
        loop.start(planner: nil, live: true, automatic: true)
        let access = AgentAccess(loop: loop, scope: InputScope(click: click))
        try refresh()
        try access.grant()
        return (loop, access, try access.observe(items: rows).id)
    }

    func refresh(level: UInt8? = nil) throws {
        let level = level ?? UInt8(clicks.count)
        let frame = Frame(jpeg: Data([level]), bounds: display, targetPID: 42)
        loop?.ingest(LiveSample(frame: frame, scene: try Scene(Array(repeating: level, count: Scene.width * Scene.height))))
    }

    func snapshot(bounds: CGRect) throws -> [WindowItem] {
        #expect(bounds == display)
        guard let first = rows.first, let duringScan else { return rows }
        duringScan(self)
        return [first] + rows.dropFirst()
    }

    func verify(_ id: String, at point: CGPoint) throws {
        verified.append(id)
        guard let hit = rows.first(where: { $0.bounds.contains(point) }), hit.enabled, hit.id == id
        else { throw AssistantError("Control moved or unavailable.") }
    }

    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        guard case .click(let position) = action else { throw AssistantError("Unexpected input.") }
        if suspendBeforeValidation { await withCheckedContinuation { queued = $0 } }
        beforeValidation?(self)
        try validate()
        let point = try position.point(in: frame.bounds)
        points.append(point)
        clicks.append(rows.first { $0.bounds.contains(point) }?.id ?? "miss")
        afterClick?(self)
        try refresh()
    }
}

@MainActor struct DesktopPolicyTests {
    @Test(arguments: [false, true])
    func exclusiveControlsNeverVerifiedAsBothChecked(afterInput: Bool) async throws {
        let board = PolicyBoard([control("a", x: 32, checked: true), control("b", x: 112)])
        let (loop, access, frame) = try board.start()
        defer { loop.stop() }
        // The application switches from A to B between the two AX reads.
        // A single scan would see two checks that never coexisted.
        board.duringScan = { board in
            if !afterInput || !board.clicks.isEmpty {
                board.rows = [control("a", x: 32), control("b", x: 112, checked: true)]
            }
        }
        let jobs = DesktopJobs()
        var verified = false
        let id = try access.enqueueChecked(id: frame, policy: .setChecked(["a", "b"], true), source: board,
                                           jobs: jobs, validate: {}, verified: { verified = true })
        let receipt = try await jobs.wait(id, timeout: .seconds(2))
        #expect(receipt.state == .failed && !verified)
        #expect(board.clicks == (afterInput ? ["b"] : []))
        #expect(board.rows.map(\.checked) == [false, true])
    }

    @Test(arguments: [false, true])
    func replacementOfThirdControlStopsBeforeSecondClick(atDispatch: Bool) async throws {
        let board = PolicyBoard([control("a", x: 32), control("b", x: 112), control("c", x: 192)])
        let (loop, access, frame) = try board.start()
        defer { loop.stop() }
        board.afterClick = {
            $0.rows[0] = control("a", x: 32, checked: true)
            if !atDispatch { $0.rows[2] = control("replacement", x: 192) }
        }
        board.beforeValidation = {
            if atDispatch && !$0.clicks.isEmpty { $0.rows[2] = control("replacement", x: 192) }
        }
        await #expect(throws: AssistantError.self) {
            try await access.perform(id: frame, policy: .setChecked(["a", "b", "c"], true), source: board)
        }
        #expect(board.clicks == ["a"])
    }

    @Test func changesDuringClickPreparationCannotVerifyInput() async throws {
        let board = PolicyBoard([control("a", x: 32), control("b", x: 112)])
        let (loop, access, frame) = try board.start()
        defer { loop.stop() }
        board.beforeValidation = {
            do { try $0.refresh(level: 1) } catch { Issue.record(error) }
        }
        // The image after dispatch repeats the unrelated pre-click image.
        // Even two agreeing accessibility reads cannot replace fresh feedback.
        board.afterClick = { $0.rows[0] = control("a", x: 32, checked: true) }
        await #expect(throws: AssistantError.self) {
            try await access.perform(id: frame, policy: .setChecked(["a", "b"], true), source: board)
        }
        #expect(board.clicks == ["a"])
    }

    @Test(arguments: [false, true])
    func cancelRevokesDeviceEvenIfItsWorkerWakesFirst(alreadyQueued: Bool) async throws {
        let board = PolicyBoard([control("a", x: 32)])
        let (loop, access, frame) = try board.start()
        defer { loop.stop() }
        let jobs = DesktopJobs()
        board.suspendBeforeValidation = alreadyQueued
        if !alreadyQueued { board.beforeValidation = { _ in jobs.cancel() } }
        let id = try access.enqueueChecked(id: frame, policy: .setChecked(["a"], true),
                                           source: board, jobs: jobs, validate: {})
        let deadline = ContinuousClock.now + .seconds(2)
        if alreadyQueued {
            while board.queued == nil && .now < deadline { await Task.yield() }
            let queued = try #require(board.queued)
            queued.resume()
            jobs.cancel()
        }
        let receipt = try await jobs.wait(id, timeout: .seconds(2))
        while jobs.busy && .now < deadline { await Task.yield() }
        #expect(receipt.state == .cancelled && !jobs.busy)
        #expect(board.clicks.isEmpty && loop.history.isEmpty)
        #expect(loop.phase == .ready && access.authorized)
    }

    @Test func groupedCheckboxesLeaveTimeToInterruptBetweenInputs() async throws {
        let board = PolicyBoard([control("a", x: 32), control("b", x: 112)])
        let (loop, access, frame) = try board.start()
        defer { loop.stop() }
        var dispatchChecks = [ContinuousClock.Instant]()
        board.beforeValidation = { _ in dispatchChecks.append(.now) }
        board.afterClick = {
            $0.rows = [control("a", x: 32, checked: true), control("b", x: 112, checked: $0.clicks.count == 2)]
        }
        _ = try await access.perform(id: frame, policy: .setChecked(["a", "b"], true), source: board)
        #expect(board.clicks == ["a", "b"])
        try #require(dispatchChecks.count == 2)
        #expect(dispatchChecks[1] - dispatchChecks[0] >= .milliseconds(80))
    }

    @Test func queuedFrameIsConsumedEvenWhenCancelledBeforeDispatch() async throws {
        let board = PolicyBoard([control("a", x: 32)])
        let (loop, access, frame) = try board.start()
        defer { loop.stop() }
        let jobs = DesktopJobs(), other = DesktopJobs()
        let policy = DesktopPolicy.setChecked(["a"], true)
        var verified = 0
        let id = try access.enqueueChecked(id: frame, policy: policy, source: board, jobs: jobs,
                                           validate: {}, verified: { verified += 1 })
        #expect(jobs.receipt(id)?.state == .pending)
        #expect(throws: AssistantError.self) { try access.observe(items: board.rows) }
        #expect(throws: AssistantError.self) {
            try access.enqueueChecked(id: frame, policy: policy, source: board, jobs: other, validate: {})
        }
        jobs.cancel()
        #expect(throws: AssistantError.self) { try access.observe(items: board.rows) }
        await #expect(throws: AssistantError.self) {
            try await access.perform(id: frame, policy: policy, source: board)
        }
        let deadline = ContinuousClock.now + .seconds(2)
        while jobs.busy && .now < deadline { await Task.yield() }
        try #require(!jobs.busy)
        #expect(jobs.receipt(id)?.state == .cancelled)
        let point = try board.rows[0].position(in: board.display)
        await #expect(throws: AssistantError.self) { try await access.perform(id: frame, action: .click(point)) }
        #expect(throws: AssistantError.self) {
            try access.enqueueChecked(id: frame, policy: policy, source: board, jobs: other, validate: {})
        }
        #expect(board.clicks.isEmpty && verified == 0)
        let fresh = try access.observe(items: board.rows)
        board.afterClick = { $0.rows = [control("a", x: 32, checked: true)] }
        _ = try await access.perform(id: fresh.id, policy: policy, source: board)
        #expect(board.clicks == ["a"])
    }

    @Test func queuedWorkRequiresTheOriginalGrantFrameAndControl() async throws {
        for change in ["refresh", "takeover", "revoke", "replace"] {
            let board = PolicyBoard([control("a", x: 32)])
            let (loop, access, frame) = try board.start()
            defer { loop.stop() }
            let jobs = DesktopJobs()
            var verified = false
            let id = try access.enqueueChecked(id: frame, policy: .setChecked(["a"], true), source: board,
                                               jobs: jobs, validate: {}, verified: { verified = true })
            switch change {
            case "refresh": try board.refresh()
            case "takeover": loop.userTookOver()
            case "revoke": loop.stop()
            default: board.rows = [control("replacement", x: 32)]
            }
            let result = try await jobs.wait(id, timeout: .seconds(2))
            #expect(result.state == (change == "replace" ? .failed : .cancelled))
            #expect(!verified && board.clicks.isEmpty)
        }
    }

    @Test func queuedVerifiedHookRequiresObservedSuccess() async throws {
        for success in [false, true] {
            let board = PolicyBoard([control("a", x: 32)])
            let (loop, access, frame) = try board.start()
            defer { loop.stop() }
            let jobs = DesktopJobs()
            var verified = 0
            if success { board.afterClick = { $0.rows = [control("a", x: 32, checked: true)] } }
            let id = try access.enqueueChecked(id: frame, policy: .setChecked(["a"], true), source: board,
                                               jobs: jobs, validate: {}, verified: { verified += 1 })
            let result = try await jobs.wait(id, timeout: .seconds(2))
            #expect(result.state == (success ? .verified : .failed))
            #expect(verified == (success ? 1 : 0))
            #expect(board.clicks == ["a"])
            #expect(!jobs.busy)
        }
    }

    @Test func reordersSameLabelControlsAndSkipsAlreadyChecked() async throws {
        let board = PolicyBoard([control("a", x: -48), control("b", x: 32, checked: true), control("c", x: 112)])
        let (loop, access, id) = try board.start()
        defer { loop.stop() }
        board.afterClick = { device in
            device.rows = [control("c", x: 192, checked: device.clicks.last == "c"),
                           control("a", x: -48, checked: true), control("b", x: 112, checked: true)]
        }
        let policy = try DesktopPolicy.parse(["action": "set_checked", "ids": ["a", "b", "c"], "checked": true])
        let result = try await access.perform(id: id, policy: policy, source: board)
        #expect(result.contains("Verified 3"))
        #expect(board.clicks == ["a", "c"])
        #expect(board.points == [CGPoint(x: -48, y: 100), CGPoint(x: 192, y: 100)])
        #expect(loop.history.count == 2)
        await #expect(throws: AssistantError.self) { try await access.perform(id: id, policy: policy, source: board) }
        #expect(board.clicks.count == 2)
    }

    @Test func noOpStillConsumesTicketAndUncheckUsesOneInput() async throws {
        let board = PolicyBoard([control("a", x: 32, checked: true)])
        let (loop, access, id) = try board.start()
        defer { loop.stop() }
        _ = try await access.perform(id: id, policy: .setChecked(["a"], true), source: board)
        #expect(board.points.isEmpty && loop.history.isEmpty)
        let clear = DesktopPolicy.setChecked(["a"], false)
        await #expect(throws: AssistantError.self) { try await access.perform(id: id, policy: clear, source: board) }
        let next = try access.observe(items: board.rows)
        board.afterClick = { $0.rows = [control("a", x: 32)] }
        _ = try await access.perform(id: next.id, policy: clear, source: board)
        #expect(board.clicks == ["a"])
    }

    @Test func invalidLaterControlPreventsEvenFirstClick() async throws {
        let a = control("a", x: 32), b = control("b", x: 112)
        for invalid in [[], [b, b], [control("replacement", x: 112)], [control("b", x: 112, enabled: false)],
                        [control("b", x: 112, checked: nil)], [control("b", x: 112, role: "button")],
                        [control("b", x: 112, label: "Different")], [control("b", x: 420)]] {
            let board = PolicyBoard([a, b])
            let (loop, access, id) = try board.start()
            defer { loop.stop() }
            board.rows = [a] + invalid
            await #expect(throws: AssistantError.self) {
                try await access.perform(id: id, policy: .setChecked(["a", "b"], true), source: board)
            }
            #expect(board.points.isEmpty && loop.history.isEmpty)
        }
    }

    @Test func pressVerifiesAgainAtDispatchAndRejectsSameLabelReplacement() async throws {
        for replace in [false, true] {
            let board = PolicyBoard([control("save", x: 32, checked: nil, role: "button")])
            let (loop, access, id) = try board.start()
            defer { loop.stop() }
            let policy = try DesktopPolicy.parse(["action": "press", "ids": ["save"]])
            if replace {
                board.beforeValidation = { $0.rows = [control("other", x: 32, checked: nil, role: "button")] }
                await #expect(throws: AssistantError.self) {
                    try await access.perform(id: id, policy: policy, source: board)
                }
                #expect(board.points.isEmpty)
            } else {
                _ = try await access.perform(id: id, policy: policy, source: board)
                #expect(board.clicks == ["save"])
            }
            #expect(board.verified.contains("save"))
        }
    }

    @Test func reorderingCanPlaceAnotherVerifiedCheckboxAtTheSamePoint() async throws {
        let board = PolicyBoard([control("a", x: 32), control("b", x: 112)])
        let (loop, access, id) = try board.start()
        defer { loop.stop() }
        board.afterClick = {
            $0.rows = [control("a", x: 112, checked: true), control("b", x: 32, checked: $0.clicks.contains("b"))]
        }
        let result = try await access.perform(id: id, policy: .setChecked(["a", "b"], true), source: board)
        #expect(result.contains("Verified 2"))
        #expect(board.clicks == ["a", "b"])
        #expect(board.points == [CGPoint(x: 32, y: 100), CGPoint(x: 32, y: 100)])
        #expect(Set(board.verified) == ["a", "b"])
        #expect(loop.history.count == 2)
    }

    @Test func repeatedPositionStillBlockedAcrossPlansAndForPressAndRawClick() async throws {
        let board = PolicyBoard([control("a", x: 32), control("b", x: 112)])
        let (loop, access, id) = try board.start()
        defer { loop.stop() }
        board.afterClick = { $0.rows = [control("a", x: 112, checked: true), control("b", x: 32)] }
        _ = try await access.perform(id: id, policy: .setChecked(["a"], true), source: board)
        for policy in [DesktopPolicy.setChecked(["b"], true), .press("b")] {
            let frame = try access.observe(items: board.rows)
            await #expect(throws: AssistantError.self) {
                try await access.perform(id: frame.id, policy: policy, source: board)
            }
        }
        let frame = try access.observe(items: board.rows)
        let point = try board.rows[1].position(in: board.display)
        await #expect(throws: AssistantError.self) {
            try await access.perform(id: frame.id, action: .click(point))
        }
        #expect(board.clicks == ["a"])
        #expect(loop.history.count == 1)
    }

    @Test func missingResultOrReplacedIdentityAtReusedPointStopsAfterOneClick() async throws {
        for moved in [false, true] {
            let board = PolicyBoard([control("a", x: 32), control("b", x: 112)])
            let (loop, access, id) = try board.start()
            defer { loop.stop() }
            if moved {
                board.afterClick = { $0.rows = [control("a", x: 112, checked: true), control("b", x: 32)] }
                // The planned checkbox moved into the old point, then a same-label
                // replacement took its place after the snapshot but before input.
                board.beforeValidation = { device in
                    if device.clicks == ["a"] { device.rows = [control("other", x: 32)] }
                }
            }
            await #expect(throws: AssistantError.self) {
                try await access.perform(id: id, policy: .setChecked(["a", "b"], true), source: board)
            }
            #expect(board.clicks == ["a"])
        }
    }

    @Test func finalCheckCatchesPreviouslySatisfiedControlChangingBack() async throws {
        let board = PolicyBoard([control("a", x: 32, checked: true), control("b", x: 112)])
        let (loop, access, id) = try board.start()
        defer { loop.stop() }
        board.afterClick = { $0.rows = [control("a", x: 32), control("b", x: 112, checked: true)] }
        await #expect(throws: AssistantError.self) {
            try await access.perform(id: id, policy: .setChecked(["a", "b"], true), source: board)
        }
        #expect(board.clicks == ["b"])
    }

    @Test func revocationOrTakeoverWhileSendingStopsRemainingInputs() async throws {
        for revoke in [false, true] {
            let board = PolicyBoard([control("a", x: 32), control("b", x: 112)])
            let (loop, access, id) = try board.start()
            defer { loop.stop() }
            board.afterClick = {
                $0.rows = [control("a", x: 32, checked: true), control("b", x: 112)]
                if revoke { $0.loop?.stop() } else { $0.loop?.userTookOver() }
            }
            await #expect(throws: AssistantError.self) {
                try await access.perform(id: id, policy: .setChecked(["a", "b"], true), source: board)
            }
            #expect(access.authorized == !revoke)
            #expect(board.clicks == ["a"])
        }
    }

    @Test func deniedClickScopeAndUnobservedIDsCannotIssueInput() async throws {
        for authorized in [false, true] {
            let board = PolicyBoard([control("a", x: 32)])
            let (loop, access, id) = try board.start(click: authorized)
            defer { loop.stop() }
            board.rows.append(control("new", x: 112))
            await #expect(throws: AssistantError.self) {
                try await access.perform(id: id, policy: .press(authorized ? "new" : "a"), source: board)
            }
            #expect(board.points.isEmpty)
        }
    }

    @Test func rejectsInvalidControlArguments() {
        let invalid: [[String: Any]] = [
            ["action": "press", "ids": []], ["action": "press", "ids": ["a", "b"]],
            ["action": "press", "ids": [""]], ["action": "press", "ids": [String(repeating: "x", count: 65)]],
            ["action": "press", "ids": ["a"], "checked": false],
            ["action": "set_checked", "ids": ["a"]], ["action": "set_checked", "ids": ["a"], "checked": 1],
            ["action": "set_checked", "ids": ["a", "a"], "checked": true],
            ["action": "set_checked", "ids": ["a", "b", "c", "d", "e", "f"], "checked": false],
            ["action": "set_checked", "ids": ["a"], "checked": false, "then_clicks": []],
            ["action": "toggle", "ids": ["a"]]
        ]
        for request in invalid {
            #expect(throws: (any Error).self) { try DesktopPolicy.parse(request) }
        }
    }
}

private func option(_ id: String, _ label: String, _ x: CGFloat, _ checked: Bool? = false,
                    role: String = "radio", group: String? = "g", enabled: Bool = true, y: CGFloat = 100) -> WindowItem {
    WindowItem(id: id, role: role, label: label, checked: checked, enabled: enabled,
               bounds: CGRect(x: x - 10, y: y - 10, width: 20, height: 20), optionGroup: group)
}

@MainActor struct SingleChoiceTests {
    let rows = [option("c", "Medium", 80, true), option("a", "Large", 144), option("b", "Small", 16)]

    @Test func requireAnExplicitNounAndUseCurrentOrder() throws {
        let start = ContinuousClock.now
        let plan = try #require(VoiceBindings(ids: ["b", "a", "c"], items: rows, now: start))
        #expect(plan.supports(.selectOption("c")) && !plan.supports(.selectOption("d")))
        #expect(!plan.supports(.setChecked(["a"], true)))
        #expect(VoiceIntent("Select option Large") == .visual)
        #expect(VoiceIntent("选择下一个选项") == .indexedOnly)
        #expect(VoiceIntent("Please select the previous tab.") == .indexedOnly)
        for (phrase, expected) in [("请帮我选择下一个选项。", "a"), ("Select the previous option!", "b"),
                                   ("Select option medium", "c"), ("选中选项Small", "b")] {
            #expect(VoiceBindings.accepts(phrase))
            guard case .selectOption(let id) = try plan.resolve(phrase, items: rows.reversed()) else {
                Issue.record("Missing option for \(phrase)")
                continue
            }
            #expect(id == expected)
            #expect(try plan.resolve(phrase, items: rows, now: start + VoiceBindings.lifetime) == nil)
        }
        for phrase in ["next", "下一个", "选择下一个标签页", "select tab large", "select option missing",
                       "选择选项Small吗", "不要选择下一个选项", "Select option Large and Small",
                       "勾选Small", "select the next option?", "选择下一个选项，然后退出"] {
            #expect(!plan.recognizes(phrase))
            #expect(try plan.resolve(phrase, items: rows) == nil)
        }
        let changed = [option("b", "Small", 144), rows[0], option("a", "Large", 16)]
        guard case .selectOption(let next) = try plan.resolve("选择下一个选项", items: changed) else {
            Issue.record("Missing reordered target")
            return
        }
        #expect(next == "b")
        let last = [option("c", "Medium", 80), option("a", "Large", 144, true), rows[2]]
        #expect(throws: AssistantError.self) { try plan.resolve("选择下一个选项", items: last) }
        // Receipt validation must not try to move again at the edge.
        try plan.validate("选择下一个选项", items: last)
        let grid = [rows[0], rows[1], option("b", "Small", 16, y: 200)]
        #expect(throws: AssistantError.self) { try plan.resolve("选择下一个选项", items: grid) }
        let overlap = [rows[0], option("a", "Large", 89), rows[2]]
        #expect(throws: AssistantError.self) { try plan.resolve("选择下一个选项", items: overlap) }
    }

    @Test func missingPeersDuplicateNamesOrConflictingSelectionCannotBeIndexed() throws {
        let ids = rows.map(\.id)
        let plan = try #require(VoiceBindings(ids: ids, items: rows))
        #expect(VoiceBindings(ids: ["a", "c"], items: rows) == nil)
        for change in [option("a", "Large", 144, true), option("a", "Large", 144, nil),
                       option("a", "Large", 144, enabled: false), option("a", "Large", 144, group: nil),
                       option("a", "Large", 144, group: "h"), option("a", "Large", 144, role: "tab"),
                       option("a", "Medium", 144), option("a", "Next", 144), option("x", "Large", 144)] {
            let altered = [rows[0], change, rows[2]]
            #expect(VoiceBindings(ids: ids, items: altered) == nil)
            #expect(throws: AssistantError.self) { try plan.resolve("Select option Small", items: altered) }
        }
        for extra in [option("d", "Thin", 0), option("d", "The Large", 0, group: "other")] {
            #expect(VoiceBindings(ids: ids, items: rows + [extra]) == nil)
            #expect(throws: AssistantError.self) { try plan.resolve("Select next option", items: rows + [extra]) }
        }
        for bad in [["action":"select_option", "ids":[]] as [String:Any],
                    ["action":"select_option", "ids":["a", "b"]],
                    ["action":"select_option", "ids":["a"], "checked":true]] {
            #expect(throws: (any Error).self) { try DesktopPolicy.parse(bad) }
        }
    }

    @Test func namedAndRelativeTabSelectionRequireVerifiedReceipts() async throws {
        func tabs(_ id: String) -> [WindowItem] {
            [option("h", "首页", 32, id == "h", role: "tab", y: 60),
             option("a", "文章", 32, id == "a", role: "tab", y: 120),
             option("p", "照片", 32, id == "p", role: "tab", y: 180)]
        }
        let board = PolicyBoard(tabs("h"))
        let (loop, access, frame) = try board.start()
        defer { loop.stop() }
        let plan = try #require(access.bindings(id: frame, ids: ["a", "p", "h"]))
        board.afterClick = { board in
            if let id = board.clicks.last { board.rows = tabs(id) }
        }
        let first = try DesktopPolicy.parse(["action":"select_option", "ids":["a"]])
        #expect(plan.supports(first))
        _ = try await access.perform(id: frame, policy: first, source: board)
        var history = LocalActionHistory()
        for (phrase, prior) in [("选择标签页文章", true), ("选择下一个标签页", false)] {
            let result = try await VoiceDesktopTurn.perform(phrase, bindings: plan, rows: board.rows, access: access, source: board) {
                try plan.validate(phrase, items: board.rows)
            }
            let receipt = try #require(result)
            #expect(receipt.state && receipt.before == [prior])
            try history.record(phrase: phrase, before: receipt.before, checked: receipt.state)
        }
        #expect(board.clicks == ["a", "p"] && board.rows == tabs("p"))
        let evidence = history.consume()
        #expect(evidence.contains("文章") && evidence.contains("next tab") && !evidence.contains("照片"))
        #expect(throws: AssistantError.self) { try history.record(phrase: "选择下一个标签页", before: [false], checked: false) }
    }

    @Test(arguments: [false, true])
    func takeoverDuringOptionScanInvalidatesInputAndReceipt(afterInput: Bool) async throws {
        let board = PolicyBoard(rows)
        let (loop, access, frame) = try board.start()
        defer { loop.stop() }
        board.duringScan = { board in
            if !afterInput || !board.clicks.isEmpty { board.loop?.userTookOver() }
        }
        board.afterClick = { board in
            board.rows[0] = option("c", "Medium", 80)
            board.rows[1] = option("a", "Large", 144, true)
        }
        var verified = false
        await #expect(throws: AssistantError.self) {
            try await access.perform(id: frame, policy: .selectOption("a"), source: board, checkedInputs: { _ in verified = true })
        }
        #expect(!verified)
        #expect(board.clicks == (afterInput ? ["a"] : []))
    }

    @Test func changesDuringDispatchOrVerificationCannotProduceSuccess() async throws {
        for phase in ["anchor", "membership", "reorder", "denied", "unchanged", "exclusive", "replacement"] {
            let board = PolicyBoard(rows)
            let (loop, access, frame) = try board.start(click: phase != "denied")
            defer { loop.stop() }
            board.beforeValidation = { board in
                switch phase {
                case "anchor":
                    board.rows[0] = option("c", "Medium", 80)
                    board.rows[2] = option("b", "Small", 16, true)
                case "membership": board.rows.append(option("d", "Thin", 120))
                case "reorder": board.rows[0] = option("c", "Medium", 170, true)
                default: break
                }
            }
            board.afterClick = { board in
                if phase == "exclusive" { board.rows[1] = option("a", "Large", 144, true) }
                if phase == "replacement" {
                    board.rows[0] = option("c", "Medium", 80)
                    board.rows[1] = option("a", "Large", 144, true)
                    board.rows[2] = option("x", "Small", 16)
                }
            }
            var verified = false
            await #expect(throws: AssistantError.self) {
                try await access.perform(id: frame, policy: .selectOption("a"), source: board, checkedInputs: { _ in verified = true })
            }
            #expect(!verified)
            #expect(board.clicks == (["unchanged", "exclusive", "replacement"].contains(phase) ? ["a"] : []))
        }
    }
}
