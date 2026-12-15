import Foundation

/// An agent may nominate visible checkboxes for exact, subsequent utterances.
/// These references never contain executable text, input coordinates or an access grant.
public struct VoiceBindings: Sendable {
    public static let lifetime: Duration = .seconds(45)
    public static let limit = 16
    private let names: [String: String]
    private let expiry: ContinuousClock.Instant

    public init?(ids: [String], items: [WindowItem], now: ContinuousClock.Instant = .now) {
        guard (1...Self.limit).contains(ids.count), Set(ids).count == ids.count, items.count <= 48 else { return nil }
        var selected = [String: String]()
        for id in ids {
            let rows = items.filter { $0.id == id }
            guard !id.isEmpty, id.utf8.count <= 64, rows.count == 1, let row = rows.first,
                  Self.eligible(row), let key = Self.key(row.label),
                  items.filter({ Self.key($0.label) == key }).count == 1 else { return nil }
            selected[key] = id
        }
        names = selected
        expiry = now + Self.lifetime
    }

    private static func eligible(_ item: WindowItem) -> Bool {
        item.enabled && item.role == "checkbox" && item.checked != nil
    }

    private static func key(_ label: String) -> String? {
        var value = label.trimmingCharacters(in: .whitespaces).lowercased()
        if value.hasPrefix("the ") { value.removeFirst(4) }
        guard (1...64).contains(value.count), value.utf8.count <= 160,
              value.rangeOfCharacter(from: .controlCharacters) == nil,
              value.rangeOfCharacter(from: CharacterSet(charactersIn: "。？！.?!,，；;、\n")) == nil
        else { return nil }
        return value
    }

    private static func parse(_ text: String) -> (String, Bool)? {
        var input = text.trimmingCharacters(in: .whitespaces).lowercased()
        if let end = input.last, "。.!！".contains(end) { input.removeLast() }
        for prefix in ["please ", "请帮我", "帮我", "请"] where input.hasPrefix(prefix) {
            input.removeFirst(prefix.count)
            break
        }
        for (prefix, desired) in [("取消勾选", false), ("勾选", true), ("uncheck ", false), ("check ", true)]
        where input.hasPrefix(prefix) {
            guard let name = key(String(input.dropFirst(prefix.count))) else { return nil }
            return (name, desired)
        }
        return nil
    }

    public static func accepts(_ text: String) -> Bool { parse(text) != nil }

    public func recognizes(_ phrase: String, now: ContinuousClock.Instant = .now) -> Bool {
        guard now < expiry, let (name, _) = Self.parse(phrase) else { return false }
        return names[name] != nil
    }

    /// A different instruction goes back to the agent. A known name that has
    /// disappeared, changed identity or become ambiguous must stop instead.
    public func resolve(_ text: String, items: [WindowItem], now: ContinuousClock.Instant = .now) throws -> DesktopPolicy? {
        guard now < expiry, let (key, desired) = Self.parse(text), let id = names[key] else { return nil }
        let matches = items.filter { Self.key($0.label) == key }
        guard items.count <= 48, matches.count == 1, let row = matches.first, row.id == id,
              items.filter({ $0.id == id }).count == 1, Self.eligible(row) else {
            throw AssistantError("The selected checkbox changed. No input sent.")
        }
        return .setChecked([id], desired)
    }
}
