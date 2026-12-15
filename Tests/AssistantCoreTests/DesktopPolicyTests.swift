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

    private func refresh() throws {
        let level = UInt8(clicks.count)
        let frame = Frame(jpeg: Data([level]), bounds: display, targetPID: 42)
        loop?.ingest(LiveSample(frame: frame, scene: try Scene(Array(repeating: level, count: Scene.width * Scene.height))))
    }

    func snapshot(bounds: CGRect) throws -> [WindowItem] {
        #expect(bounds == display)
        return rows
    }

    func verify(_ id: String, at point: CGPoint) throws {
        verified.append(id)
        guard let hit = rows.first(where: { $0.bounds.contains(point) }), hit.enabled, hit.id == id
        else { throw AssistantError("Control moved or unavailable.") }
    }

    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        guard case .click(let position) = action else { throw AssistantError("Unexpected input.") }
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

    @Test func missingResultOrRepeatedLocationStopsAfterOneClick() async throws {
        for moved in [false, true] {
            let board = PolicyBoard([control("a", x: 32), control("b", x: 112)])
            let (loop, access, id) = try board.start()
            defer { loop.stop() }
            // A changed frame alone cannot prove success. A different ID at the old point
            // must still respect the live loop's repeated-input protection.
            if moved { board.afterClick = { $0.rows = [control("a", x: 112, checked: true), control("b", x: 32)] } }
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
