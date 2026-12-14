import Foundation
import Testing
@testable import IsiXBackupCore

/// Every user-facing string exists in English and Brazilian Portuguese, with
/// the same placeholders, and every key the code asks for exists.
@Suite struct LocalizationTests {
    static let languages = ["en", "pt-BR"]

    static func table(_ language: String) throws -> [String: String] {
        let url = TestStrings.resources.appendingPathComponent("\(language).lproj/Localizable.strings")
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(plist as? [String: String])
    }

    static func placeholders(_ text: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: #"%(\d+\$)?[@dfs]"#)
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map {
            String(text[Range($0.range, in: text)!])
        }
    }

    /// The keys the code passes to `L10n`, literally or built from an enumeration.
    static func keysUsedInCode() throws -> Set<String> {
        let sources = TestStrings.resources.deletingLastPathComponent().deletingLastPathComponent()
        let regex = try NSRegularExpression(pattern: #"L10n\.(?:string|format)\("([^"\\]+)""#)
        var keys = Set<String>()
        let enumerator = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                keys.insert(String(text[Range(match.range(at: 1), in: text)!]))
            }
        }
        keys.formUnion(VerificationMode.allCases.map { "verification.\($0.rawValue)" })
        keys.formUnion([BackupFailure.Stage.readingDatabase, .queryingDestination, .sending, .verifying].map { "stage.\($0.rawValue)" })
        keys.formUnion(BackupMode.allCases.map { "mode." + $0.rawValue })
        keys.formUnion(BackupSchedule.Frequency.allCases.map { "frequency." + $0.rawValue })
        keys.formUnion(["studyUID", "outcome", "attempts", "sentInstances", "sentBytes", "stage", "problem", "finishedAt"].map { "export." + $0 })
        return keys
    }

    @Test func languagesHaveTheSameKeys() throws {
        let english = try Self.table("en")
        let portuguese = try Self.table("pt-BR")
        #expect(Set(english.keys) == Set(portuguese.keys))
    }

    @Test(arguments: languages) func everyKeyUsedInCodeIsTranslated(language: String) throws {
        let table = try Self.table(language)
        let missing = try Self.keysUsedInCode().subtracting(table.keys)
        #expect(missing.isEmpty, "missing in \(language): \(missing.sorted())")
    }

    @Test func placeholdersMatchAcrossLanguages() throws {
        let english = try Self.table("en")
        let portuguese = try Self.table("pt-BR")
        for (key, text) in english {
            #expect(Self.placeholders(text) == Self.placeholders(portuguese[key] ?? ""), "placeholders of \(key)")
        }
    }

    /// The line the application's plugin manager shows under the plugin's name,
    /// read from each language's `InfoPlist.strings`.
    @Test func pluginManagerLineIsInBothLanguages() throws {
        func lines(_ language: String) throws -> [String: String] {
            let url = TestStrings.resources.appendingPathComponent("\(language).lproj/InfoPlist.strings")
            let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
            return try #require(plist as? [String: String])
        }
        let english = try lines("en")
        let portuguese = try lines("pt-BR")
        #expect(Set(english.keys) == Set(portuguese.keys))
        let line = try #require(english["CFBundleGetInfoString"])
        #expect(!line.isEmpty && portuguese["CFBundleGetInfoString"].map { !$0.isEmpty && $0 != line } == true)
    }

    @Test func portugueseIsReadThroughL10nsBundle() throws {
        let bundle = TestStrings.lproj("pt-BR")
        #expect(bundle.localizedString(forKey: "window.stop", value: nil, table: nil) == "Parar")
    }
}
