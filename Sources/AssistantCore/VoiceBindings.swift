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
            // These aliases can only *block* a group. They never widen the
            // grammar that authorizes clicks or rename a selected control.
            let label = item.label.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
                .replacing(/[&＆与與及]/, with: "和")
            guard let parts = list(label), parts.count > 1 else { return nil }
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

    private struct Request {
        let targets: [String]
        let checked: Bool
        var replaced: String?
    }

    private static func parse(_ text: String) -> Request? {
        guard text.utf8.count <= 1024, text.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        var input = text.trimmingCharacters(in: .whitespaces).lowercased()
        if let end = input.last, "。.!！".contains(end) { input.removeLast() }
        for prefix in ["please ", "请帮我", "帮我", "请"] where input.hasPrefix(prefix) {
            input.removeFirst(prefix.count)
            break
        }
        for (prefix, desired) in [("取消勾选", false), ("勾选", true), ("uncheck ", false), ("check ", true)]
        where input.hasPrefix(prefix) {
            var body = String(input.dropFirst(prefix.count))
            if prefix == "check " || prefix == "uncheck " {
                for start in ["the checkboxes ", "the checkbox ", "checkboxes ", "checkbox "] where body.hasPrefix(start) {
                    body.removeFirst(start.count)
                    break
                }
            }
            // A single explicit self-correction within one final transcript.
            // Never reinterpret filler, a bare "instead", or an unbound name.
            if prefix == "勾选" || prefix == "取消勾选",
               let match = body.wholeMatch(of: /([^，,、。和]+?)[，,。 ]*不对[，,。 ]*改成([^，,、。和]+)/),
               let old = key(String(match.1)), let new = key(String(match.2)),
               old != new, ![old, new].contains(where: { isModifier($0) || isClause($0) || $0.contains("改成") }) {
                return Request(targets: [new], checked: desired, replaced: old)
            }
            // Control labels are untrusted. A second command, condition or
            // negation must not become a target just because a label matches.
            guard let keys = list(body), !keys.contains(where: isModifier),
                  keys.count == 1 || !keys.contains(where: isClause)
            else { return nil }
            return Request(targets: keys, checked: desired)
        }
        return nil
    }

    public static func accepts(_ text: String) -> Bool { parse(text) != nil }

    /// Only names already spoken by the user. The frame and any other
    /// labels in the accessibility index stay on the Mac.
    public static func spokenTargets(_ text: String, checked: Bool) -> [String]? {
        guard let request = parse(text), request.checked == checked else { return nil }
        return request.targets
    }

    /// Syntax only. A group still needs a complete match in the current window.
    public static func acceptsGroup(_ text: String) -> Bool {
        guard let request = parse(text) else { return false }
        return request.targets.count > 1
    }

    private func selection(_ phrase: String, now: ContinuousClock.Instant) -> Request? {
        guard now < expiry, let request = Self.parse(phrase),
              request.targets.allSatisfy({ names[$0] != nil }),
              !Self.ambiguous(request.targets, among: compoundLabels) else { return nil }
        if let old = request.replaced, names[old] == nil { return nil }
        return request
    }

    public func recognizes(_ phrase: String, now: ContinuousClock.Instant = .now) -> Bool {
        selection(phrase, now: now) != nil
    }

    /// A different instruction goes back to the agent. A known name that has
    /// disappeared, changed identity or become ambiguous must stop instead.
    public func resolve(_ text: String, items: [WindowItem], now: ContinuousClock.Instant = .now) throws -> DesktopPolicy? {
        guard let request = selection(text, now: now) else { return nil }
        let keys = request.targets
        let changed = AssistantError("The selected checkbox changed. No input sent.")
        guard items.count <= 48, keys.count == 1 || !Self.ambiguous(keys, among: Self.compounds(in: items)) else {
            throw changed
        }
        let byLabel = Dictionary(grouping: items) { Self.key($0.label) }
        func verifiedID(_ key: String) throws -> String {
            guard let id = names[key], let matches = byLabel[key], matches.count == 1, let row = matches.first, row.id == id,
                  items.filter({ $0.id == id }).count == 1, Self.eligible(row) else { throw changed }
            return id
        }
        if let old = request.replaced { _ = try verifiedID(old) }
        return .setChecked(try keys.map(verifiedID), request.checked)
    }
}
