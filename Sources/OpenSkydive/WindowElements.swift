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
    private var serial = 0
    // A partial list may guide the agent but cannot establish a unique spoken name.
    private(set) var complete = false

    func validate(_ plan: VoiceBindings, phrase: String) throws {
        guard complete, try plan.resolve(phrase, items: bindings.map(\.item)) != nil else {
            throw CancellationError()
        }
    }

    // The single-use frame ID grants access. These short names only select
    // controls within the grant. Never recycle an ID for a replacement.
    private func nextID() -> String {
        serial += 1
        return "c" + String(serial)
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
    }

    func snapshot(bounds: CGRect) throws -> [WindowItem] {
        complete = false
        let previous = bindings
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
                queue += children(of: element, limit: maxNodes - queue.count)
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
        // Revisit only these bound AX objects (at most five), with the actual
        // target last. Never replace a binding or traverse the whole window here.
        for item in selection.filter({ $0.id != id }) + [target] {
            guard .now < deadline, let binding = bindings.first(where: { $0.item == item }),
                  let role = scopedRole(of: binding.element),
                  control(binding.element, id: item.id, role: role, within: visible,
                          at: item.id == id ? point : nil, deadline: deadline) == item else {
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
                         at point: CGPoint?, deadline: ContinuousClock.Instant) -> WindowItem? {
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
        return WindowItem(id: id, role: tab ? "tab" : kind, label: label,
                          checked: hasState ? binary(values[4]) : nil, enabled: enabled, bounds: rect)
    }

    private func binary(_ value: AnyObject) -> Bool? {
        guard let number = value as? NSNumber else { return nil }
        if number == 0 { return false }
        if number == 1 { return true }
        return nil // Indeterminate and mixed states are not unchecked.
    }
}
