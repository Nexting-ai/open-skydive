import Foundation

/// An agent may nominate visible checkboxes or a complete single-choice group.
/// These references never contain executable text, input coordinates or an access grant.
public struct VoiceBindings: Sendable {
    public static let lifetime: Duration = .seconds(45)
    public static let limit = 16
    private let strategy: VoiceStrategy?
    public let endpoint: VoiceStrategy.Endpoint?
    private let names: [String: String]
    /// Read-only hints for prelocating controls. Never a selection or authorization.
    public var nominated: [String: String] { names }
    private let compoundLabels: [[String]]
    private let expiry: ContinuousClock.Instant
    private let choice: (group: String, role: String)?


    public init?(ids: [String], items: [WindowItem], now: ContinuousClock.Instant = .now) {
        self.init(ids: ids, strategy: nil, items: items, now: now)
    }

    public init?(strategy: VoiceStrategy, items: [WindowItem], now: ContinuousClock.Instant = .now) {
        guard strategy.valid else { return nil }
        self.init(ids: strategy.ids.sorted(), strategy: strategy, items: items, now: now)
    }

    private init?(ids: [String], strategy: VoiceStrategy?, items: [WindowItem], now: ContinuousClock.Instant) {
        self.strategy = strategy
        guard (1...Self.limit).contains(ids.count), Set(ids).count == ids.count, items.count <= 48 else { return nil }
        if let first = ids.first, let peers = try? WindowItem.options(containing: first, in: items),
           let group = peers.first?.optionGroup {
            // A missing, disabled or deliberately omitted sibling must never be skipped.
            guard strategy == nil, Set(peers.map(\.id)) == Set(ids) else { return nil }
            choice = (group, peers[0].role)
        } else {
            choice = nil
        }
        let byLabel = Dictionary(grouping: items) { Self.key($0.label) }
        var selected = [String: String]()
        for id in ids {
            let rows = items.filter { $0.id == id }
            guard !id.isEmpty, id.utf8.count <= 64, rows.count == 1, let row = rows.first,
                  choice != nil || Self.eligible(row), let key = Self.key(row.label),
                  choice == nil || Self.optionName(key),
                  byLabel[key]?.count == 1 else { return nil }
            selected[key] = id
        }
        names = selected
        if let strategy {
            // A short endpoint must not truncate a longer label, even one the
            // agent did not nominate or one on a disabled control.
            func safe(_ ids: [String]) -> Set<String> {
                Set(selected.compactMap { name, id in
                    guard ids.contains(id), !Self.isClause(name), !Self.isModifier(name),
                          !Self.hasLongerLabel(name, in: items) else { return nil }
                    return name
                })
            }
            endpoint = VoiceStrategy.Endpoint(check: safe(strategy.check), uncheck: safe(strategy.uncheck))
        } else { endpoint = nil }
        compoundLabels = Self.compounds(in: items).filter { parts in parts.allSatisfy { selected[$0] != nil } }
        expiry = now + Self.lifetime
    }

    private static func hasLongerLabel(_ name: String, in items: [WindowItem]) -> Bool {
        items.contains { item in
            let label = key(item.label) ?? item.label.lowercased().trimmingCharacters(in: .whitespaces)
            return label != name && label.hasPrefix(name)
        }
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

    private static func normalized(_ text: String) -> String? {
        guard text.utf8.count <= 1024, text.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        var input = text.trimmingCharacters(in: .whitespaces).lowercased()
        if let end = input.last, "。.!！".contains(end) { input.removeLast() }
        for prefix in ["please ", "请帮我", "帮我", "请"] where input.hasPrefix(prefix) {
            input.removeFirst(prefix.count)
            break
        }
        return input
    }

    private static func parse(_ text: String) -> Request? {
        guard let input = normalized(text) else { return nil }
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

    /// Use explicit control nouns even for relative commands. Bare "next" might
    /// refer to the page, track or sentence, not the previously indexed group.
    struct Option {
        let role: String
        let name: String?
        let direction: Int
    }

    private static func optionName(_ name: String) -> Bool {
        !isModifier(name) && !isClause(name) &&
        !name.contains(/和|选择|选中|[上下]一|改成|什么意思|\b(?:next|previous|select|instead|also)\b/)
    }

    static func option(_ text: String) -> Option? {
        guard let phrase = normalized(text) else { return nil }
        if let m = phrase.wholeMatch(of: /(?:选择|选中)(上|下)一个(选项|标签页)/) {
            return Option(role: m.2 == "选项" ? "radio" : "tab", name: nil, direction: m.1 == "下" ? 1 : -1)
        }
        if let m = phrase.wholeMatch(of: /select (?:the )?(next|previous) (option|tab)/) {
            return Option(role: m.2 == "option" ? "radio" : "tab", name: nil, direction: m.1 == "next" ? 1 : -1)
        }
        guard let m = phrase.wholeMatch(of: /(?:(?:选择|选中)(选项|标签页)|select (?:the )?(option|tab) )(.+)/),
              let noun = m.1 ?? m.2, let name = key(String(m.3)), optionName(name) else { return nil }
        return Option(role: noun == "选项" || noun == "option" ? "radio" : "tab", name: name, direction: 0)
    }

    public static func accepts(_ text: String) -> Bool { parse(text) != nil || option(text) != nil }
    public static func acceptsOption(_ text: String) -> Bool { option(text) != nil }

    public func supports(_ policy: DesktopPolicy) -> Bool {
        switch policy {
        case .selectOption(let id): return choice != nil && names.values.contains(id)
        case .setChecked: return choice == nil
        default: return false
        }
    }

    // A native group's order may differ from enumeration order. Only resolve
    // a single visible row or column with no overlap. Never wrap or skip.
    private static func adjacent(_ rows: [WindowItem], direction: Int) throws -> String {
        let invalid = AssistantError("No unambiguous adjacent option.")
        let horizontal = rows.map { $0.bounds.minY }.max()! < rows.map { $0.bounds.maxY }.min()!
        let vertical = rows.map { $0.bounds.minX }.max()! < rows.map { $0.bounds.maxX }.min()!
        guard horizontal != vertical else { throw invalid }
        let ordered = rows.sorted { horizontal ? $0.bounds.minX < $1.bounds.minX : $0.bounds.minY < $1.bounds.minY }
        guard zip(ordered, ordered.dropFirst()).allSatisfy({ lhs, rhs in
            horizontal ? lhs.bounds.maxX <= rhs.bounds.minX : lhs.bounds.maxY <= rhs.bounds.minY
        }), let index = ordered.firstIndex(where: { $0.checked == true }),
            ordered.indices.contains(index + direction) else { throw invalid }
        return ordered[index + direction].id
    }

    private func peers(_ items: [WindowItem]) throws -> [WindowItem] {
        let invalid = AssistantError("The selected option group changed.")
        guard let choice, let first = names.values.first else { throw invalid }
        let peers = try WindowItem.options(containing: first, in: items)
        let labels = Dictionary(grouping: items) { Self.key($0.label) }
        guard peers.count == names.count, peers.allSatisfy({ row in
            guard row.optionGroup == choice.group, row.role == choice.role,
                  let key = Self.key(row.label) else { return false }
            return names[key] == row.id && labels[key]?.count == 1
        }) else { throw invalid }
        return peers
    }

    /// Recheck identity after a click without resolving "next" a second time.
    /// AgentAccess pins the resolved ID and initial selection through dispatch.
    public func validate(_ phrase: String, items: [WindowItem], now: ContinuousClock.Instant = .now) throws {
        if choice != nil {
            guard recognizes(phrase, now: now) else { throw CancellationError() }
            _ = try peers(items)
        } else if try resolve(phrase, items: items, now: now) == nil { throw CancellationError() }
    }

    /// Only names already spoken by the user. The frame and any other
    /// labels in the accessibility index stay on the Mac.
    public static func spokenTargets(_ text: String, checked: Bool) -> [String]? {
        guard let request = parse(text), request.checked == checked else { return nil }
        return request.targets
    }

    static func singleCommand(_ text: String, checked: Bool) -> String? {
        guard let request = parse(text), request.checked == checked, request.replaced == nil,
              request.targets.count == 1 else { return nil }
        return request.targets.first
    }

    public func fastCommand(_ text: String, now: ContinuousClock.Instant = .now) -> Bool {
        now < expiry && endpoint?.matches(text) == true && recognizes(text, now: now)
    }

    /// Syntax only. A group still needs a complete match in the current window.
    public static func acceptsGroup(_ text: String) -> Bool {
        guard let request = parse(text) else { return false }
        return request.targets.count > 1
    }

    private func selection(_ phrase: String, now: ContinuousClock.Instant) -> Request? {
        guard choice == nil, now < expiry, let request = Self.parse(phrase),
              request.targets.allSatisfy({ names[$0] != nil }),
              !Self.ambiguous(request.targets, among: compoundLabels) else { return nil }
        if let old = request.replaced, names[old] == nil { return nil }
        if let strategy {
            let allowed = request.checked ? strategy.check : strategy.uncheck
            guard request.targets.allSatisfy({ name in names[name].map(allowed.contains) == true }) else { return nil }
        }
        return request
    }

    public func recognizes(_ phrase: String, now: ContinuousClock.Instant = .now) -> Bool {
        if let choice {
            guard now < expiry, let option = Self.option(phrase), option.role == choice.role else { return false }
            return option.name.map { names[$0] != nil } ?? true
        }
        return selection(phrase, now: now) != nil
    }

    /// A different instruction goes back to the agent. A known name that has
    /// disappeared, changed identity or become ambiguous must stop instead.
    public func resolve(_ text: String, items: [WindowItem], now: ContinuousClock.Instant = .now) throws -> DesktopPolicy? {
        if choice != nil {
            guard recognizes(text, now: now), let option = Self.option(text) else { return nil }
            let rows = try peers(items)
            if let name = option.name, let id = names[name] { return .selectOption(id) }
            return .selectOption(try Self.adjacent(rows, direction: option.direction))
        }
        guard let request = selection(text, now: now) else { return nil }
        let keys = request.targets
        let changed = AssistantError("The selected checkbox changed. No input sent.")
        guard items.count <= 48, keys.count == 1 || !Self.ambiguous(keys, among: Self.compounds(in: items)) else {
            throw changed
        }
        // A matching prefix can appear after planning. Never act on the
        // earlier endpoint if the current screen could complete the name.
        if endpoint?.matches(text) == true, let name = keys.first,
           Self.hasLongerLabel(name, in: items) { throw changed }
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
