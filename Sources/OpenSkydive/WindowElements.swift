import AppKit
import AssistantCore

/// Session-local AX identities. Only controls in the latest successful scan can be verified.
@MainActor final class WindowElements {
    private struct Binding {
        let element: AXUIElement
        let item: WindowItem
    }

    private let maxNodes = 192
    private let maxControls = 48
    private let pid: pid_t
    private let window: AXUIElement
    private let app: AXUIElement
    private var bindings: [Binding] = []
    private var groups: [String: AXUIElement] = [:]
    private var serial = 0
    // A partial list may guide the agent but cannot establish a unique spoken name.
    private(set) var complete = false

    func validate(_ plan: VoiceBindings, phrase: String) throws {
        guard complete else { throw CancellationError() }
        try plan.validate(phrase, items: bindings.map(\.item))
    }

    // The single-use frame ID grants access. These short names only select
    // controls within the grant. Never recycle an ID for a replacement.
    private func nextID(_ prefix: String = "c") -> String {
        serial += 1
        return prefix + String(serial)
    }

    init(pid: pid_t, window: AXUIElement) {
        self.pid = pid
        self.window = window
        app = AXUIElementCreateApplication(pid)
    }

    func matches(pid: pid_t, window: AXUIElement) -> Bool {
        self.pid == pid && CFEqual(self.window, window)
    }

    func keepOnly(_ ids: Set<String>) {
        bindings.removeAll { !ids.contains($0.item.id) }
        let active = Set(bindings.compactMap { $0.item.optionGroup })
        groups = groups.filter { active.contains($0.key) }
    }

    func snapshot(bounds: CGRect) throws -> [WindowItem] {
        complete = false
        let previous = bindings
        let priorGroups = groups
        groups.removeAll()
        var candidates: [(AXUIElement, String, [AXUIElement])] = []
        bindings = []
        let deadline = ContinuousClock.now + .milliseconds(60)
        try requireFocus()
        guard let frame = frame(of: window), frame.intersects(bounds) else { return [] }
        let visible = frame.intersection(bounds)
        complete = true
        var next: [Binding] = []
        var queue = children(of: window, limit: maxNodes)
        var index = 0
        while index < queue.count, next.count < maxControls, .now < deadline {
            try Task.checkCancellation()
            let element = queue[index]
            index += 1
            guard let role = scopedRole(of: element) else { complete = false; continue }
            switch role {
            case kAXGroupRole, kAXTabGroupRole, kAXRadioGroupRole, kAXScrollAreaRole, kAXSplitGroupRole,
                 kAXToolbarRole, kAXTableRole, kAXRowRole, kAXCellRole, kAXListRole, kAXOutlineRole,
                 kAXGridRole, kAXLayoutAreaRole, "AXWebArea":
                let children = children(of: element, limit: maxNodes - queue.count)
                queue += children
                if role == kAXRadioGroupRole {
                    candidates.append((element, "radio", children))
                } else if role == kAXTabGroupRole {
                    // AXChildren may also contain the selected tab's content view.
                    if let tabs = tabs(of: element) { candidates.append((element, "tab", tabs)) }
                }
            case kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, "AXTab":
                guard !next.contains(where: { CFEqual($0.element, element) }) else { continue }
                let id = previous.first { CFEqual($0.element, element) }?.item.id ?? nextID()
                if let item = control(element, id: id, role: role, within: visible, at: nil, deadline: deadline) {
                    next.append(Binding(element: element, item: item))
                } else if role == kAXCheckBoxRole { complete = false }
            default: continue
            }
        }
        try requireFocus()
        complete = complete && index == queue.count && .now < deadline
        // Only expose a group when the OS identifies every member and all
        // of them were observed. Never infer membership from nearby labels.
        if complete {
            var indexed: [(AXUIElement, [Int])] = []
            var memberships = Array(repeating: 0, count: next.count)
            for (parent, role, members) in candidates where (2...VoiceBindings.limit).contains(members.count) {
                let indexes = members.compactMap { member in next.firstIndex { CFEqual($0.element, member) } }
                for index in indexes { memberships[index] += 1 }
                guard indexes.count == members.count,
                      indexes.filter({ next[$0].item.checked == true }).count == 1,
                      indexes.allSatisfy({ next[$0].item.role == role && next[$0].item.checked != nil && next[$0].item.enabled })
                else { continue }
                indexed.append((parent, indexes))
            }
            for (parent, indexes) in indexed where indexes.allSatisfy({ memberships[$0] == 1 }) {
                let token = priorGroups.first { CFEqual($0.value, parent) }?.key ?? nextID("g")
                groups[token] = parent
                for index in indexes {
                    let binding = next[index], item = binding.item
                    let grouped = WindowItem(id: item.id, role: item.role, label: item.label, checked: item.checked,
                                             enabled: item.enabled, bounds: item.bounds, optionGroup: token)
                    next[index] = Binding(element: binding.element, item: grouped)
                }
            }
        }
        bindings = next
        return next.map(\.item)
    }

    func verify(_ id: String, at point: CGPoint) throws {
        guard let target = bindings.first(where: { $0.item.id == id }) else { throw CancellationError() }
        try verifySelection([target.item], clicking: id, at: point, bounds: target.item.bounds)
    }

    func verifySelection(_ selection: [WindowItem], clicking id: String, at point: CGPoint, bounds: CGRect) throws {
        let deadline = ContinuousClock.now + .milliseconds(60)
        guard let target = selection.first(where: { $0.id == id }),
              target.enabled, target.bounds.contains(point),
              target.role != "checkbox" || target.checked != nil else { throw CancellationError() }
        try requireFocus()
        guard let frame = frame(of: window) else { throw CancellationError() }
        let visible = frame.intersection(bounds)
        // A relative choice depends on the whole native group. Re-read its
        // membership as well as every bound peer, without traversing the window
        // each time the device checks for a takeover while waiting for focus.
        if selection.count > 1, let group = target.optionGroup {
            guard complete, let parent = groups[group], let role = scopedRole(of: parent),
                  selection.allSatisfy({ $0.optionGroup == group && $0.role == target.role }),
                  bindings.map(\.item).filter({ $0.optionGroup == group }).sorted(by: { $0.id < $1.id }) == selection
            else { throw CancellationError() }
            var members: [AXUIElement]
            switch (role, target.role) {
            case (kAXRadioGroupRole, "radio"):
                members = children(of: parent, limit: VoiceBindings.limit)
            case (kAXTabGroupRole, "tab"):
                guard let tabs = tabs(of: parent) else { throw CancellationError() }
                members = tabs
            default:
                throw CancellationError()
            }
            guard complete, members.count == selection.count else { throw CancellationError() }
            for peer in selection {
                guard let binding = bindings.first(where: { $0.item == peer }),
                      let index = members.firstIndex(where: { CFEqual($0, binding.element) }) else {
                    throw CancellationError()
                }
                members.remove(at: index)
            }
        }
        // Revisit only these bound AX objects (at most five), with the actual
        // target last. Never replace a binding or traverse the whole window here.
        for item in selection.filter({ $0.id != id }) + [target] {
            guard .now < deadline, let binding = bindings.first(where: { $0.item == item }),
                  let role = scopedRole(of: binding.element),
                  control(binding.element, id: item.id, role: role, within: visible,
                          at: item.id == id ? point : nil, deadline: deadline, group: item.optionGroup) == item else {
                throw CancellationError()
            }
        }
        try requireFocus()
        guard .now < deadline else { throw CancellationError() }
    }

    private func requireFocus() throws {
        try Task.checkCancellation()
        guard pid > 1, pid != getpid(), AXIsProcessTrusted(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              owns(window), owns(app), let focused = attributes(app, [kAXFocusedWindowAttribute])?.first,
              CFEqual(focused, window) else { throw CancellationError() }
    }

    private func owns(_ element: AXUIElement) -> Bool {
        var owner: pid_t = 0
        return AXUIElementGetPid(element, &owner) == .success && owner == pid
            && AXUIElementSetMessagingTimeout(element, 0.015) == .success
    }

    private func attributes(_ element: AXUIElement, _ keys: [String]) -> [AnyObject]? {
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &result) == .success,
              let values = result as? [AnyObject], values.count == keys.count else { return nil }
        return values
    }

    private func scopedRole(of element: AXUIElement) -> String? {
        guard owns(element), let values = attributes(element, [kAXRoleAttribute, kAXWindowAttribute]),
              CFEqual(values[1], window) else { return nil }
        return values[0] as? String
    }

    private func tabs(of element: AXUIElement) -> [AXUIElement]? {
        var result: CFArray?
        guard AXUIElementCopyAttributeValues(element, kAXTabsAttribute as CFString,
                                            0, VoiceBindings.limit + 1, &result) == .success,
              let values = result as? [AnyObject], values.count <= VoiceBindings.limit,
              values.allSatisfy({ CFGetTypeID($0) == AXUIElementGetTypeID() }) else { return nil }
        return values.map { $0 as! AXUIElement }
    }

    private func children(of element: AXUIElement, limit: Int) -> [AXUIElement] {
        var result: CFArray?
        guard limit > 0, AXUIElementCopyAttributeValues(element, kAXChildrenAttribute as CFString,
                                                       0, limit + 1, &result) == .success,
              let values = result as? [AnyObject] else { complete = false; return [] }
        if values.count > limit { complete = false }
        return values.prefix(limit).compactMap {
            guard CFGetTypeID($0) == AXUIElementGetTypeID() else { complete = false; return nil }
            return ($0 as! AXUIElement)
        }
    }

    private func frame(of element: AXUIElement) -> CGRect? {
        var position = CGPoint.zero
        var size = CGSize.zero
        guard let values = attributes(element, [kAXPositionAttribute, kAXSizeAttribute]),
              CFGetTypeID(values[0]) == AXValueGetTypeID(), CFGetTypeID(values[1]) == AXValueGetTypeID(),
              AXValueGetValue(values[0] as! AXValue, .cgPoint, &position),
              AXValueGetValue(values[1] as! AXValue, .cgSize, &size),
              position.x.isFinite, position.y.isFinite, size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: position, size: size)
    }

    private func hit(_ element: AXUIElement, at point: CGPoint) -> Bool {
        let system = AXUIElementCreateSystemWide()
        // The system-wide timeout is process-wide. Reset it after this synchronous hit test.
        guard AXUIElementSetMessagingTimeout(system, 0.015) == .success else { return false }
        defer { AXUIElementSetMessagingTimeout(system, 0) }
        var result: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &result) == .success,
              let result, owns(result) else { return false }
        if CFEqual(result, element) { return true }
        // Some buttons expose their noninteractive label or icon as a direct child.
        guard let role = scopedRole(of: result), role == kAXStaticTextRole || role == kAXImageRole,
              let parent = attributes(result, [kAXParentAttribute])?.first else { return false }
        return CFEqual(parent, element)
    }

    private func control(_ element: AXUIElement, id: String, role: String, within visible: CGRect,
                         at point: CGPoint?, deadline: ContinuousClock.Instant, group: String? = nil) -> WindowItem? {
        let kind: String
        switch role {
        case kAXButtonRole: kind = "button"
        case kAXCheckBoxRole: kind = "checkbox"
        case kAXRadioButtonRole: kind = "radio"
        case "AXTab": kind = "tab"
        default: return nil
        }
        guard .now < deadline, let rect = frame(of: element), visible.contains(rect),
              .now < deadline, hit(element, at: point ?? CGPoint(x: rect.midX, y: rect.midY)),
              .now < deadline else { return nil }
        // Never request AXValue from text fields, static content, or arbitrary descendants.
        var keys = [kAXTitleAttribute, kAXDescriptionAttribute, kAXEnabledAttribute, kAXSubroleAttribute]
        let hasState = kind == "checkbox" || kind == "radio"
        if hasState { keys.append(kAXValueAttribute) }
        guard let values = attributes(element, keys),
              let label = values.prefix(2).compactMap({ $0 as? String }).first(where: {
                  !$0.isEmpty && $0.utf8.count <= 256 && $0.rangeOfCharacter(from: .controlCharacters) == nil
              }), let enabled = binary(values[2]) else { return nil }
        let tab = (kind == "radio" || kind == "button") && values[3] as? String == "AXTabButton"
        var state = hasState ? binary(values[4]) : nil
        if state == nil, tab || kind == "tab", let selected = attributes(element, [kAXSelectedAttribute])?.first {
            state = binary(selected)
        }
        return WindowItem(id: id, role: tab ? "tab" : kind, label: label,
                          checked: state, enabled: enabled, bounds: rect, optionGroup: group)
    }

    private func binary(_ value: AnyObject) -> Bool? {
        guard let number = value as? NSNumber else { return nil }
        if number == 0 { return false }
        if number == 1 { return true }
        return nil // Indeterminate and mixed states are not unchecked.
    }
}
