import Foundation
import Testing
@testable import IsiXBackupCore

@Suite struct BackupSettingsTests {
    @Test func defaults() {
        let settings = BackupSettings()
        #expect(settings.destinationNodeID == nil)
        #expect(settings.verification == .studyLevel)
        #expect(settings.verifyAfterSending)
        #expect(settings.maxAttempts == 3)
        #expect(settings.maxConcurrentStudies == 2)
        #expect(settings.needsQuery)
    }

    @Test func numbersAreClampedToTheirRange() {
        let settings = BackupSettings(maxAttempts: 50, maxConcurrentStudies: 0)
        #expect(settings.maxAttempts == BackupSettings.attemptsRange.upperBound)
        #expect(settings.maxConcurrentStudies == BackupSettings.concurrencyRange.lowerBound)
    }

    @Test func decodingFillsMissingAndUnknownValues() throws {
        let json = #"{"destinationNodeID":"PACS@pacs:104","verification":"somethingNew","maxAttempts":99}"#
        let settings = try JSONDecoder().decode(BackupSettings.self, from: Data(json.utf8))
        #expect(settings.destinationNodeID == "PACS@pacs:104")
        #expect(settings.verification == .studyLevel)
        #expect(settings.maxAttempts == 10)
        #expect(settings.maxConcurrentStudies == 2)
    }

    @Test func noQueryNeededWhenEverythingIsSentUnchecked() {
        let settings = BackupSettings(verification: .none, verifyAfterSending: false)
        #expect(!settings.needsQuery)
    }

    @Test func storeRoundTripsAndDefaultsWhenMissing() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = BackupSettingsStore(fileURL: folder.appendingPathComponent("settings.json"))
        #expect(try store.load() == BackupSettings())
        let changed = BackupSettings(destinationNodeID: "A@h:1", verification: .seriesLevel, maxAttempts: 5)
        try store.save(changed)
        #expect(try store.load() == changed)
    }
}

@Suite struct BackupSettingsRecoveryTests {
    @Test func unreadableFileIsKeptAsideAndReported() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("settings.json")
        try Data("{not json".utf8).write(to: url)
        let store = BackupSettingsStore(fileURL: url)

        #expect(throws: BackupSettingsStore.StoreError.self) { try store.load() }
        let result = try store.loadRecoveringUnreadableFile()
        #expect(result.settings == BackupSettings())
        let preserved = try #require(result.preservedUnreadableFile)
        #expect(preserved.lastPathComponent.hasPrefix("settings.unreadable-"))
        #expect(try Data(contentsOf: preserved) == Data("{not json".utf8))
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func readableFileIsNotMoved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = BackupSettingsStore(fileURL: folder.appendingPathComponent("settings.json"))
        try store.save(BackupSettings(destinationNodeID: "A@h:1"))
        let result = try store.loadRecoveringUnreadableFile()
        #expect(result.preservedUnreadableFile == nil)
        #expect(result.settings.destinationNodeID == "A@h:1")
    }
}
