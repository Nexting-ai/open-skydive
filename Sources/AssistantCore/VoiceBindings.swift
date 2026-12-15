import Foundation

/// An agent may nominate visible checkboxes for exact, subsequent utterances.
/// These references never contain executable text, input coordinates or an access grant.
public struct VoiceBindings: Sendable {
    public static let lifetime: Duration = .seconds(45)
    public static let limit = 16
    private let names: [String: String]
    private let compoundLabels: [[String]]
    private let expiry: ContinuousClock.Instant

    public init?(ids: [String], items: [WindowItem], now: ContinuousClock.Instant = .now) {
        guard (1...Self.limit).contains(ids.count), Set(ids).count == ids.count, items.count <= 48 else { return nil }
        let byLabel = Dictionary(grouping: items) { Self.key($0.label) }
        var selected = [String: String]()
        for id in ids {
            let rows = items.filter { $0.id == id }
            guard !id.isEmpty, id.utf8.count <= 64, rows.count == 1, let row = rows.first,
                  Self.eligible(row), let key = Self.key(row.label),
                  byLabel[key]?.count == 1 else { return nil }
            selected[key] = id
        }
        names = selected
        compoundLabels = Self.compounds(in: items).filter { parts in parts.allSatisfy { selected[$0] != nil } }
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

    // Keep empty fields and repeated names invalid. "and" is a whole word,
    // so a name like "Candy" remains an ordinary single target.
    private static func list(_ text: String) -> [String]? {
        guard text.utf8.count <= 1024 else { return nil }
        let fields = text.lowercased().split(separator: /, +and +| +and +|[,，、和]/,
                                            maxSplits: 5, omittingEmptySubsequences: false)
        guard (1...5).contains(fields.count) else { return nil }
        let keys = fields.compactMap { key(String($0)) }
        guard keys.count == fields.count, Set(keys).count == keys.count else { return nil }
        return keys
    }

    // "Daily and Weekly" might itself label a different control. Check
    // every contiguous part of a request, both at nomination and at use.
    private static func compounds(in items: [WindowItem]) -> [[String]] {
        items.compactMap { item in
            guard item.label.contains(where: { " ,，、和".contains($0) }),
                  let parts = list(item.label), parts.count > 1 else { return nil }
            return parts
        }
    }

    private static func ambiguous(_ keys: [String], among labels: [[String]]) -> Bool {
        labels.contains { label in keys.indices.contains { keys[$0...].starts(with: label) } }
    }

    private static func isModifier(_ name: String) -> Bool {
        name.contains(/勾选|取消|如果|假如|除非|否则|只要|是否|能否|然后|退出|停止|^别|[不勿或吗呢]/) ||
        name.contains(/\b(?:and|or|no|not|never|don['’]t|if|unless|except|then|check|uncheck|exit|stop)\b/)
    }

    private static func isClause(_ name: String) -> Bool {
        name.contains(/^(?:打开|关闭|点击|删除|发送|运行|帮我|再)/) ||
        name.contains(/^(?:my|your|our|their|please|click|open|close|delete|send|run|fix|tell|show)\b/)
    }

    private static func parse(_ text: String) -> ([String], Bool)? {
        guard text.utf8.count <= 1024, text.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        var input = text.trimmingCharacters(in: .whitespaces).lowercased()
        if let end = input.last, "。.!！".contains(end) { input.removeLast() }
        for prefix in ["please ", "请帮我", "帮我", "请"] where input.hasPrefix(prefix) {
            input.removeFirst(prefix.count)
            break
        }
        for (prefix, desired) in [("取消勾选", false), ("勾选", true), ("uncheck ", false), ("check ", true)]
        where input.hasPrefix(prefix) {
            let body = String(input.dropFirst(prefix.count))
            // Control labels are untrusted. A second command, condition or
            // negation must not become a target just because a label matches.
            guard let keys = list(body), !keys.contains(where: isModifier),
                  keys.count == 1 || !keys.contains(where: isClause)
            else { return nil }
            return (keys, desired)
        }
        return nil
    }

    public static func accepts(_ text: String) -> Bool { parse(text) != nil }

    /// Syntax only. A group still needs a complete match in the current window.
    public static func acceptsGroup(_ text: String) -> Bool {
        guard let (keys, _) = parse(text) else { return false }
        return keys.count > 1
    }

    private func selection(_ phrase: String, now: ContinuousClock.Instant) -> ([String], Bool)? {
        guard now < expiry, let (keys, desired) = Self.parse(phrase),
              keys.allSatisfy({ names[$0] != nil }), !Self.ambiguous(keys, among: compoundLabels) else { return nil }
        return (keys, desired)
    }

    public func recognizes(_ phrase: String, now: ContinuousClock.Instant = .now) -> Bool {
        selection(phrase, now: now) != nil
    }

    /// A different instruction goes back to the agent. A known name that has
    /// disappeared, changed identity or become ambiguous must stop instead.
    public func resolve(_ text: String, items: [WindowItem], now: ContinuousClock.Instant = .now) throws -> DesktopPolicy? {
        guard let (keys, desired) = selection(text, now: now) else { return nil }
        let changed = AssistantError("The selected checkbox changed. No input sent.")
        guard items.count <= 48, keys.count == 1 || !Self.ambiguous(keys, among: Self.compounds(in: items)) else {
            throw changed
        }
        let byLabel = Dictionary(grouping: items) { Self.key($0.label) }
        let ids = try keys.map { key in
            guard let id = names[key], let matches = byLabel[key], matches.count == 1, let row = matches.first, row.id == id,
                  items.filter({ $0.id == id }).count == 1, Self.eligible(row) else { throw changed }
            return id
        }
        return .setChecked(ids, desired)
    }
}
