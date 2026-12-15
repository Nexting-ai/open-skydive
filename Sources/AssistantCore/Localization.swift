import Foundation

/// The signed macOS app bundles translations. Unbundled tools use English.
/// Substitute only the placeholders in the template, never in user input.
public func L(_ key: String, _ values: any CustomStringConvertible...) -> String {
    let template = Bundle.main.localizedString(forKey: key, value: key, table: nil)
    guard !values.isEmpty else { return template }
    let parts = template.components(separatedBy: "%@")
    guard parts.count == values.count + 1 else { return key }
    return zip(values, parts.dropFirst()).reduce(parts[0]) { $0 + $1.0.description + $1.1 }
}

extension Action {
    /// Keep model history independent of the display language.
    public var displayText: String {
        switch self {
        case .click(let position):
            return L("Click at (%@, %@)", String(format: "%.2f%%", position.x * 100),
                     String(format: "%.2f%%", position.y * 100))
        case .type(let text): return L("Type “%@”", text)
        case .done(let text): return text
        }
    }
}
