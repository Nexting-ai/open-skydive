import AssistantCore
import Foundation
import Testing

struct LocalizationTests {
    private let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func read(_ locale: String, _ name: String) throws -> [String: String] {
        let url = root.appendingPathComponent("Support/Localization/\(locale).lproj/\(name).strings")
        let data = try Data(contentsOf: url)
        let table = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(table as? [String: String])
    }

    @Test(arguments: ["en", "zh-Hans", "zh-Hant", "ja", "ko", "fr", "de", "es", "pt-BR"])
    func completeCatalog(_ locale: String) throws {
        for name in ["Localizable", "InfoPlist"] {
            let reference = try read("en", name)
            let localized = try read(locale, name)
            #expect(Set(reference.keys) == Set(localized.keys))
            for (key, value) in localized {
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #expect(value.components(separatedBy: "%@").count == key.components(separatedBy: "%@").count)
            }
        }
        let privacy = try read(locale, "InfoPlist")
        #expect(privacy["NSMicrophoneUsageDescription"] != nil)
        #expect(privacy["NSSpeechRecognitionUsageDescription"] != nil)
    }

    @Test func userInputDoesNotBecomeAFormatString() {
        let text = "50% %@ %s 👋"
        #expect(Action.type(text).displayText.contains(text))
        #expect(Action.done(text).displayText == text)
        #expect(L("%@ / %@", text, 2) == text + " / 2")
    }
}
