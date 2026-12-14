import Foundation
@testable import IsiXBackupCore

/// Makes `L10n` read the plugin's English strings, so tests see real messages.
enum TestStrings {
    static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/IsiXBackupPlugin/Resources", isDirectory: true)

    static func lproj(_ language: String) -> Bundle {
        Bundle(url: resources.appendingPathComponent("\(language).lproj", isDirectory: true))!
    }

    /// Call from a suite's `init`.
    static func useEnglish() {
        _ = configured
    }

    private static let configured: Void = {
        L10n.configure(bundle: lproj("en"))
    }()
}
