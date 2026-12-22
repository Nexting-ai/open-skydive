import AppKit
import AssistantCore
import ScreenCaptureKit

@MainActor final class MacDesktop: NSObject, Desktop, LiveDevice {
    weak var panel: NSPanel?
    var scope = InputScope()
    let clickPreparationTime = Duration.milliseconds(30)
    var takeover: (() -> Void)?
    var willIssue: (() -> Void)?
    private let eventTag = Int64.random(in: 1...Int64.max)
    private var lastApp: NSRunningApplication?
    private var capturedApp: NSRunningApplication?
    private var executing = false
    private var navigationMonitor: TakeoverMonitor?

    override init() {
        super.init()
        rememberFrontApp()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(rememberFrontApp),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }

    @objc private func rememberFrontApp() {
        if let app = NSWorkspace.shared.frontmostApplication,
           app.processIdentifier != getpid(), app.bundleIdentifier != "org.openskydive.desktop", app.activationPolicy == .regular {
            lastApp = app
        }
    }

    static let screenHelp = L("Allow OpenSkydive in System Settings → Privacy & Security → Screen & System Audio Recording, then reopen the app.")
    static let inputHelp = L("Allow OpenSkydive in System Settings → Privacy & Security → Accessibility, then retry.")

    func isOwnEvent(_ event: NSEvent) -> Bool {
        event.cgEvent?.getIntegerValueField(.eventSourceUserData) == eventTag
    }

    func targetAvailable() -> Bool {
        guard let target = capturedApp, !target.isHidden, !target.isTerminated,
              let front = NSWorkspace.shared.frontmostApplication else { return false }
        return front == target || (front.processIdentifier == getpid() && lastApp == target)
    }

    func bindLiveTarget() -> (pid: Int32, name: String)? {
        guard !executing else { return nil }
        rememberFrontApp()
        capturedApp = nil
        guard let app = lastApp, app.bundleIdentifier != "org.openskydive.desktop", !app.isTerminated, !app.isHidden,
              app.processIdentifier > 0, app.processIdentifier != getpid() else { return nil }
        capturedApp = app
        return (app.processIdentifier, app.localizedName ?? "PID \(app.processIdentifier)")
    }

    func capture() async throws -> Frame {
        guard CGPreflightScreenCaptureAccess() else { throw AssistantError(Self.screenHelp) }
        rememberFrontApp()
        let app = lastApp
        let id = CGMainDisplayID()
        let bounds = CGDisplayBounds(id)
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw AssistantError(L("Cannot list displays. %@ %@", Self.screenHelp, error.localizedDescription))
        }
        try Task.checkCancellation()
        guard let display = content.displays.first(where: { $0.displayID == id }),
              let ownApp = content.applications.first(where: { $0.processID == getpid() }) else {
            throw AssistantError(L("Cannot isolate the main display. Keep this window visible and retry."))
        }
        let filter = SCContentFilter(display: display, excludingApplications: content.applications.filter { $0.processID == ownApp.processID || $0.bundleIdentifier == "org.openskydive.desktop" }, exceptingWindows: [])
        let config = SCStreamConfiguration()
        let scale = min(1, 1600 / max(bounds.width, bounds.height))
        config.width = Int((bounds.width * scale).rounded())
        config.height = Int((bounds.height * scale).rounded())
        config.showsCursor = false
        config.scalesToFit = true
        let shot = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try Task.checkCancellation()
        guard let jpeg = NSBitmapImageRep(cgImage: shot).representation(using: .jpeg, properties: [.compressionFactor: 0.78]),
              NSImage(data: jpeg) != nil else { throw AssistantError(L("Screenshot preview unavailable.")) }
        capturedApp = app
        return Frame(jpeg: jpeg, bounds: bounds, displayID: id,
                     targetPID: app?.processIdentifier, targetName: app?.localizedName ?? L("Unknown app"))
    }

    private func check(_ frame: Frame, app: NSRunningApplication, requireFocus: Bool) throws {
        try Task.checkCancellation()
        try frame.requireFresh()
        guard AXIsProcessTrusted() else { throw AssistantError(Self.inputHelp) }
        guard CGMainDisplayID() == frame.displayID, CGDisplayBounds(frame.displayID) == frame.bounds else {
            throw AssistantError(L("Display changed. Restart the session."))
        }
        let front = NSWorkspace.shared.frontmostApplication
        guard !app.isTerminated, !app.isHidden, app == capturedApp, app == lastApp,
              app.processIdentifier == frame.targetPID, app.processIdentifier != getpid(),
              front == app || (!requireFocus && front?.processIdentifier == getpid()),
              !requireFocus || (app.isActive && panel?.isKeyWindow == false) else {
            throw AssistantError(L("App changed or focus unclear. Input stopped. Select the target app first."))
        }
        guard NSEvent.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              NSEvent.pressedMouseButtons == 0 else {
            throw AssistantError(L("Release mouse buttons and modifier keys and retry."))
        }
    }

    func perform(_ action: Action, on frame: Frame) async throws {
        try await performLive(action, on: frame, validate: {})
        try await Task.sleep(for: .milliseconds(450))
    }

    func performLive(_ action: Action, on frame: Frame,
                     validate: @escaping @MainActor () throws -> Void) async throws {
        try Task.checkCancellation()
        try action.validate()
        try scope.validate(action)
        if case .done = action { throw AssistantError(L("A completion message cannot trigger input.")) }
        guard !executing, let app = capturedApp else {
            throw AssistantError(L("No target app or another action is running."))
        }
        executing = true
        defer { executing = false }
        let monitor = TakeoverMonitor(eventTag: eventTag, onTakeover: takeover)
        func verify(requireFocus: Bool = true) throws {
            try Task.checkCancellation()
            guard !monitor.interrupted else { throw AssistantError(L("Manual takeover. Input stopped.")) }
            try check(frame, app: app, requireFocus: requireFocus)
            try validate()
        }
        try verify(requireFocus: false)
        try monitor.start()
        defer { monitor.stop() }
        guard app.isActive || app.activate() else {
            throw AssistantError(L("Cannot restore the original app. Select it and retry."))
        }
        try verify(requireFocus: false)
        // Activation is asynchronous. Wait for actual focus instead of a fixed delay.
        let deadline = ContinuousClock.now + .seconds(1)
        while (!app.isActive || panel?.isKeyWindow == true) && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
            try verify(requireFocus: false)
        }
        try await Task.sleep(for: clickPreparationTime)
        try verify()
        let focus = InputFocus()
        switch action {
        case .click(let position):
            let point = try position.point(in: frame.bounds)
            try await focus.verifyClick(point, pid: app.processIdentifier)
            try verify()
            let cocoa = CGPoint(x: point.x, y: frame.bounds.height - point.y)
            guard let panel, !panel.isVisible || !panel.frame.insetBy(dx: -2, dy: -2).contains(cocoa) else {
                throw AssistantError(L("Assistant covers the target. Move it and retry."))
            }
            guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
                  let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)
            else { throw AssistantError(L("Cannot create a click event.")) }
            down.setIntegerValueField(.eventSourceUserData, value: eventTag)
            up.setIntegerValueField(.eventSourceUserData, value: eventTag)
            down.flags = []
            up.flags = []
            // A down/up pair must remain indivisible, including on cancellation.
            try verify()
            willIssue?()
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        case .type(let text):
            for character in text {
                try verify()
                try await focus.verifyText(pid: app.processIdentifier)
                try verify()
                guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                      let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false)
                else { throw AssistantError(L("Cannot create a keyboard event.")) }
                let units = Array(character.utf16)
                for event in [down, up] {
                    event.setIntegerValueField(.eventSourceUserData, value: eventTag)
                    event.flags = []
                    event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                }
                try verify()
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
                try await Task.sleep(for: .milliseconds(35))
                try verify()
            }
        case .done:
            throw AssistantError(L("A completion message cannot trigger input."))
        }
    }
}

/// Latch locally before notifying the UI. A missing callback cannot let an action continue.
@MainActor private final class TakeoverMonitor {
    let eventTag: Int64
    let onTakeover: (() -> Void)?
    private(set) var interrupted = false
    private var local: Any?
    private var global: Any?
    private let initial = NSEvent.mouseLocation

    init(eventTag: Int64, onTakeover: (() -> Void)?) {
        self.eventTag = eventTag
        self.onTakeover = onTakeover
    }

    func start() throws {
        let mask: NSEvent.EventTypeMask = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown,
                                          .otherMouseDown, .mouseMoved, .leftMouseDragged,
                                          .rightMouseDragged, .otherMouseDragged, .scrollWheel]
        global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.observe(event)
        }
        local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.observe(event)
            return event
        }
        guard global != nil, local != nil else {
            stop()
            throw AssistantError(L("Cannot detect manual takeover. Input canceled."))
        }
    }

    private func observe(_ event: NSEvent) {
        guard !interrupted, event.cgEvent?.getIntegerValueField(.eventSourceUserData) != eventTag else { return }
        if event.type == .mouseMoved {
            let point = NSEvent.mouseLocation
            if hypot(point.x - initial.x, point.y - initial.y) < 4 { return }
        }
        interrupted = true
        onTakeover?()
    }

    func stop() {
        if let global { NSEvent.removeMonitor(global) }
        if let local { NSEvent.removeMonitor(local) }
        global = nil
        local = nil
    }
}

/// Isolate cross-process accessibility calls from Stop and keyboard handling.
private actor InputFocus {
    private var original: AXUIElement?

    private func checkOwner(_ element: AXUIElement, pid: pid_t) throws {
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid else {
            throw AssistantError(L("Target obscured or in another app. Stopped."))
        }
    }

    func verifyClick(_ point: CGPoint, pid: pid_t) throws {
        try Task.checkCancellation()
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let hit else {
            throw AssistantError(L("Cannot verify target app. Click canceled."))
        }
        try checkOwner(hit, pid: pid)
    }

    func verifyText(pid: pid_t) throws {
        try Task.checkCancellation()
        var element: CFTypeRef?
        let target = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(target, 0.25)
        let result = AXUIElementCopyAttributeValue(target, kAXFocusedUIElementAttribute as CFString, &element)
        guard result == .success, let element, CFGetTypeID(element) == AXUIElementGetTypeID() else {
            throw AssistantError(L("Cannot verify focus. Typing canceled."))
        }
        let focused = element as! AXUIElement
        try checkOwner(focused, pid: pid)
        if let original, !CFEqual(original, focused) {
            throw AssistantError(L("Focus changed. Typing stopped."))
        }
        original = focused
        AXUIElementSetMessagingTimeout(focused, 0.25)
        var role: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focused, kAXRoleAttribute as CFString, &role) == .success,
              let role = role as? String, role == kAXTextFieldRole || role == kAXTextAreaRole else {
            throw AssistantError(L("No recognized text field in focus. Typing canceled."))
        }
        var subrole: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(focused, kAXSubroleAttribute as CFString, &subrole)
        guard status == .attributeUnsupported || status == .noValue ||
                (status == .success && subrole is String && subrole as? String != kAXSecureTextFieldSubrole) else {
            throw AssistantError(L("Possible password or unknown field. Typing canceled."))
        }
        var writable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(focused, kAXValueAttribute as CFString, &writable) == .success,
              writable.boolValue else { throw AssistantError(L("Field locked or unverified. Typing canceled.")) }
    }
}

/// Every probe retrieves its own AX references. No mutable AX object is
/// shared between the main actor and the executor doing cross-process I/O.
private struct BrowserTarget {
    let window: AXUIElement
    let field: AXUIElement
    let page: String?
    let value: String?

    static let rejected = AssistantError("Browser focus changed or unavailable. Check the target before continuing.")

    private static func read(_ element: AXUIElement, _ name: String) throws -> CFTypeRef? {
        try Task.checkCancellation()
        guard AXUIElementSetMessagingTimeout(element, 0.04) == .success else { throw rejected }
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, name as CFString, &value) {
        case .success:
            guard let value else { throw rejected }
            return value
        case .attributeUnsupported, .noValue: return nil
        default: throw rejected
        }
    }

    static func focusedWindow(pid: pid_t) throws -> AXUIElement {
        try element(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute, pid: pid)
    }

    private static func element(_ owner: AXUIElement, _ attribute: String, pid: pid_t) throws -> AXUIElement {
        guard let value = try read(owner, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { throw rejected }
        let result = value as! AXUIElement
        var actual: pid_t = 0
        guard AXUIElementGetPid(result, &actual) == .success, actual == pid else { throw rejected }
        return result
    }

    private static func location(_ value: CFTypeRef?) -> String? {
        let text = (value as? URL)?.absoluteString ?? value as? String
        guard let text, !text.isEmpty else { return nil }
        return text
    }

    static func inspect(pid: pid_t, key: NavigationPlan.Key) throws -> BrowserTarget {
        let app = AXUIElementCreateApplication(pid)
        let window = try element(app, kAXFocusedWindowAttribute, pid: pid)
        let field = try element(app, kAXFocusedUIElementAttribute, pid: pid)
        guard try read(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
              let role = try read(field, kAXRoleAttribute) as? String,
              CFEqual(try element(field, kAXWindowAttribute, pid: pid), window) else { throw rejected }
        if let subrole = try read(field, kAXSubroleAttribute) {
            guard let name = subrole as? String, name != kAXSecureTextFieldSubrole else { throw rejected }
        }
        if key == .enter {
            guard role == kAXTextFieldRole else { throw rejected }
            // A web page can itself contain a toolbar. Verify the entire
            // path up to the bound window before accepting the location field.
            var node = field
            var toolbar = false
            for _ in 0..<12 {
                node = try element(node, kAXParentAttribute, pid: pid)
                if CFEqual(node, window) {
                    guard toolbar else { throw rejected }
                    return BrowserTarget(window: window, field: field, page: nil,
                                         value: try read(field, kAXValueAttribute) as? String)
                }
                guard let parent = try read(node, kAXRoleAttribute) as? String, parent != "AXWebArea" else { throw rejected }
                if parent == kAXToolbarRole { toolbar = true }
            }
            throw rejected
        }
        if key == .find || key == .address { return BrowserTarget(window: window, field: field, page: nil, value: nil) }
        guard ["AXWebArea", kAXGroupRole, kAXScrollAreaRole, "AXCanvas", "AXImage"].contains(role) else { throw rejected }
        // Some browsers expose the URL only on the focused web area.
        var page = location(try read(window, kAXDocumentAttribute))
        if page == nil {
            var node = field
            for _ in 0..<10 {
                if try read(node, kAXRoleAttribute) as? String == "AXWebArea" {
                    page = location(try read(node, kAXURLAttribute))
                    break
                }
                node = try element(node, kAXParentAttribute, pid: pid)
            }
        }
        // Chrome can expose the containing scroll view as the focus,
        // with the web area immediately below it. Never pick among tabs.
        if page == nil, role == kAXScrollAreaRole,
           let children = try read(field, kAXVisibleChildrenAttribute) as? [AXUIElement], children.count <= 12 {
            var matches: [AXUIElement] = []
            for child in children where try read(child, kAXRoleAttribute) as? String == "AXWebArea" {
                var owner: pid_t = 0
                guard AXUIElementGetPid(child, &owner) == .success, owner == pid,
                      CFEqual(try element(child, kAXWindowAttribute, pid: pid), window) else { throw rejected }
                matches.append(child)
            }
            if matches.count == 1 { page = location(try read(matches[0], kAXURLAttribute)) }
        }
        guard let page else { throw rejected }
        return BrowserTarget(window: window, field: field, page: page, value: nil)
    }

    static func probe(pid: pid_t, key: NavigationPlan.Key) async throws -> sending BrowserTarget {
        try inspect(pid: pid, key: key)
    }
}

/// A navigation grant is scoped to one foreground browser window. One
/// address confirmation can only follow a verified type into that same field.
@MainActor final class BrowserFocus {
    private let window: AXUIElement
    private var initial: BrowserTarget?
    private var address: (field: AXUIElement, typed: String?)?
    init(window: AXUIElement) { self.window = window }

    static func current(pid: pid_t) throws -> BrowserFocus {
        BrowserFocus(window: try BrowserTarget.focusedWindow(pid: pid))
    }

    /// Return often gives an immediate animation of the old toolbar. Do not
    /// present that as the destination. A redirect needs a fresh observation.
    func waitForPage(pid: pid_t, expected: String,
                     validate: @MainActor () throws -> Void) async throws -> Bool {
        let deadline = ContinuousClock.now + .seconds(3)
        var stable: ContinuousClock.Instant?
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(80))
            try validate()
            guard let current = try? await BrowserTarget.probe(pid: pid, key: .down),
                  CFEqual(window, current.window),
                  let page = current.page, BrowserAddress.matches(page, expected: expected) else {
                stable = nil
                continue
            }
            if let stable, ContinuousClock.now - stable >= .milliseconds(320) {
                try validate()
                return true
            }
            if stable == nil { stable = .now }
        }
        return false
    }

    var typedAddress: String? { address?.typed }

    func resetBatch() { initial = nil }
    func resetAddress() { address = nil }

    func captureAddress(pid: pid_t) throws {
        resetAddress()
        let observed = try BrowserTarget.inspect(pid: pid, key: .enter)
        guard CFEqual(window, observed.window) else { throw BrowserTarget.rejected }
        address = (observed.field, nil)
    }

    func confirmTyped(_ text: String, pid: pid_t) throws {
        let captured = address
        resetAddress()
        guard let captured, captured.typed == nil, BrowserAddress.valid(text) else { throw BrowserTarget.rejected }
        let observed = try BrowserTarget.inspect(pid: pid, key: .enter)
        guard CFEqual(window, observed.window), CFEqual(captured.field, observed.field),
              observed.value?.utf8.elementsEqual(text.utf8) == true else { throw BrowserTarget.rejected }
        address = (observed.field, text)
    }

    func validate(_ key: NavigationPlan.Key, app: NSRunningApplication) async throws {
        let prior = address
        resetAddress()
        guard let bundle = app.bundleIdentifier,
              ["com.google.Chrome", "com.apple.Safari", "com.microsoft.edgemac", "com.brave.Browser",
               "org.mozilla.firefox"].contains(bundle) else { throw BrowserTarget.rejected }
        let observed = try await BrowserTarget.probe(pid: app.processIdentifier, key: key)
        guard CFEqual(window, observed.window) else { throw BrowserTarget.rejected }
        if key == .enter {
            guard let prior, let typed = prior.typed, CFEqual(prior.field, observed.field),
                  observed.value?.utf8.elementsEqual(typed.utf8) == true else { throw BrowserTarget.rejected }
        } else if let page = observed.page {
            if let initial, !CFEqual(initial.field, observed.field) || initial.page != page { throw BrowserTarget.rejected }
            initial = observed
        }
    }
}

extension MacDesktop {
    /// Keep takeover latched across the gaps between consecutive key pairs.
    func monitorNavigation() throws -> () -> Void {
        guard !executing, navigationMonitor == nil, scope.type else { throw CancellationError() }
        let monitor = TakeoverMonitor(eventTag: eventTag, onTakeover: takeover)
        try monitor.start()
        navigationMonitor = monitor
        return {
            guard self.navigationMonitor === monitor else { return }
            monitor.stop()
            self.navigationMonitor = nil
        }
    }

    func sendBrowserKey(_ key: NavigationPlan.Key, frame: Frame, focus: BrowserFocus,
                        validate: @MainActor () throws -> Void) async throws -> ContinuousClock.Instant {
        guard !executing, scope.type, CGPreflightScreenCaptureAccess(), let app = capturedApp, let monitor = navigationMonitor,
              !monitor.interrupted else { throw CancellationError() }
        executing = true
        defer { executing = false }
        try validate()
        try check(frame, app: app, requireFocus: true)
        try await focus.validate(key, app: app)
        let code: CGKeyCode
        switch key {
        case .left: code = 123
        case .right: code = 124
        case .down: code = 125
        case .up: code = 126
        case .pageUp: code = 116
        case .pageDown: code = 121
        case .enter: code = 36
        case .address: code = 37
        case .find: code = 3
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else {
            throw AssistantError(L("Cannot create a keyboard event."))
        }
        for event in [down, up] {
            event.flags = (key == .address || key == .find) ? .maskCommand : []
            event.setIntegerValueField(.eventSourceUserData, value: eventTag)
        }
        try validate()
        try check(frame, app: app, requireFocus: true)
        guard scope.type, CGPreflightScreenCaptureAccess(), navigationMonitor === monitor, !monitor.interrupted else { throw CancellationError() }
        let sent = ContinuousClock.now
        down.postToPid(app.processIdentifier)
        up.postToPid(app.processIdentifier)
        return sent
    }
}
