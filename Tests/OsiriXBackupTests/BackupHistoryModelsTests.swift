import XCTest
@testable import OsiriXBackupPlugin

final class BackupHistoryModelsTests: XCTestCase {

    // MARK: - BackupSnapshotEntry

    func testBackupSnapshotEntryInitializesFromMemberwise() {
        let date = Date(timeIntervalSinceReferenceDate: 0)
        let entry = BackupSnapshotEntry(hash: "abc123", date: date, name: "Patient A", imageCount: 42)

        XCTAssertEqual(entry.hash, "abc123")
        XCTAssertEqual(entry.date, date)
        XCTAssertEqual(entry.name, "Patient A")
        XCTAssertEqual(entry.imageCount, 42)
    }

    func testBackupSnapshotEntryInitializesFromValidDictionary() {
        let date = Date(timeIntervalSinceReferenceDate: 1_000)
        let dict: NSDictionary = [
            "hash": "deadbeef",
            "date": date,
            "name": "Scan B",
            "imageCount": NSNumber(value: 10)
        ]

        let entry = BackupSnapshotEntry(dictionary: dict)

        XCTAssertNotNil(entry)
        XCTAssertEqual(entry?.hash, "deadbeef")
        XCTAssertEqual(entry?.date, date)
        XCTAssertEqual(entry?.name, "Scan B")
        XCTAssertEqual(entry?.imageCount, 10)
    }

    func testBackupSnapshotEntryReturnsNilFromDictionaryMissingHash() {
        let dict: NSDictionary = ["date": Date()]
        XCTAssertNil(BackupSnapshotEntry(dictionary: dict))
    }

    func testBackupSnapshotEntryReturnsNilFromDictionaryMissingDate() {
        let dict: NSDictionary = ["hash": "abc"]
        XCTAssertNil(BackupSnapshotEntry(dictionary: dict))
    }

    func testBackupSnapshotEntryUsesDefaultNameWhenMissing() {
        let date = Date()
        let dict: NSDictionary = ["hash": "xyz", "date": date]
        let entry = BackupSnapshotEntry(dictionary: dict)

        XCTAssertNotNil(entry)
        XCTAssertEqual(entry?.name, "")
        XCTAssertEqual(entry?.imageCount, 0)
    }

    func testBackupSnapshotEntryRoundTripsThroughDictionary() {
        let date = Date(timeIntervalSinceReferenceDate: 2_000)
        let original = BackupSnapshotEntry(hash: "ff00ff", date: date, name: "Study X", imageCount: 7)
        let dict = original.toDictionary()
        let restored = BackupSnapshotEntry(dictionary: dict)

        XCTAssertNotNil(restored)
        XCTAssertEqual(restored?.hash, original.hash)
        XCTAssertEqual(restored?.date, original.date)
        XCTAssertEqual(restored?.name, original.name)
        XCTAssertEqual(restored?.imageCount, original.imageCount)
    }

    func testBackupSnapshotEntryToDictionaryContainsAllKeys() {
        let entry = BackupSnapshotEntry(hash: "h1", date: Date(), name: "n1", imageCount: 5)
        let dict = entry.toDictionary()

        XCTAssertNotNil(dict["hash"])
        XCTAssertNotNil(dict["date"])
        XCTAssertNotNil(dict["name"])
        XCTAssertNotNil(dict["imageCount"])
    }

    // MARK: - BackupRecord

    func testBackupRecordInitializesFromMemberwise() {
        let date = Date()
        let entry = BackupSnapshotEntry(hash: "h", date: date, name: "n", imageCount: 1)
        let record = BackupRecord(date: date, snapshot: ["uid1": entry], studyCount: 1)

        XCTAssertEqual(record.date, date)
        XCTAssertEqual(record.studyCount, 1)
        XCTAssertEqual(record.snapshot.count, 1)
    }

    func testBackupRecordInitializesFromValidDictionary() {
        let date = Date(timeIntervalSinceReferenceDate: 3_000)
        let entryDict: NSDictionary = [
            "hash": "aa",
            "date": date,
            "name": "Patient",
            "imageCount": NSNumber(value: 3)
        ]
        let dict: NSDictionary = [
            "date": date,
            "snapshot": NSDictionary(dictionary: ["uid1": entryDict]),
            "studyCount": NSNumber(value: 1)
        ]

        let record = BackupRecord(dictionary: dict)

        XCTAssertNotNil(record)
        XCTAssertEqual(record?.date, date)
        XCTAssertEqual(record?.studyCount, 1)
        XCTAssertEqual(record?.snapshot.count, 1)
        XCTAssertEqual(record?.snapshot["uid1"]?.hash, "aa")
    }

    func testBackupRecordReturnsNilFromDictionaryMissingDate() {
        let dict: NSDictionary = ["snapshot": NSDictionary()]
        XCTAssertNil(BackupRecord(dictionary: dict))
    }

    func testBackupRecordReturnsNilFromDictionaryMissingSnapshot() {
        let dict: NSDictionary = ["date": Date()]
        XCTAssertNil(BackupRecord(dictionary: dict))
    }

    func testBackupRecordSkipsInvalidEntriesInSnapshot() {
        let date = Date()
        let validEntry: NSDictionary = ["hash": "valid", "date": date, "name": "ok", "imageCount": NSNumber(value: 1)]
        let invalidEntry: NSDictionary = ["wrongKey": "nope"]
        let snapshotDict = NSDictionary(dictionary: ["good": validEntry, "bad": invalidEntry])
        let dict: NSDictionary = ["date": date, "snapshot": snapshotDict]

        let record = BackupRecord(dictionary: dict)

        XCTAssertNotNil(record)
        XCTAssertEqual(record?.snapshot.count, 1)
        XCTAssertNotNil(record?.snapshot["good"])
        XCTAssertNil(record?.snapshot["bad"])
    }

    func testBackupRecordFallsBackToSnapshotCountWhenStudyCountMissing() {
        let date = Date()
        let entryDict: NSDictionary = ["hash": "hh", "date": date, "name": "", "imageCount": NSNumber(value: 0)]
        let snapshotDict = NSDictionary(dictionary: ["uid1": entryDict, "uid2": entryDict])
        let dict: NSDictionary = ["date": date, "snapshot": snapshotDict]

        let record = BackupRecord(dictionary: dict)

        XCTAssertNotNil(record)
        XCTAssertEqual(record?.studyCount, 2)
    }

    func testBackupRecordRoundTripsThroughDictionary() {
        let date = Date(timeIntervalSinceReferenceDate: 5_000)
        let entry = BackupSnapshotEntry(hash: "round", date: date, name: "Trip", imageCount: 9)
        let original = BackupRecord(date: date, snapshot: ["key": entry], studyCount: 1)
        let dict = original.toDictionary()
        let restored = BackupRecord(dictionary: dict)

        XCTAssertNotNil(restored)
        XCTAssertEqual(restored?.date, original.date)
        XCTAssertEqual(restored?.studyCount, original.studyCount)
        XCTAssertEqual(restored?.snapshot["key"]?.hash, original.snapshot["key"]?.hash)
    }

    // MARK: - BackupHistory

    func testBackupHistoryInitializesEmpty() {
        let history = BackupHistory()

        XCTAssertNil(history.lastFullBackup)
        XCTAssertNil(history.lastIncrementalBackup)
        XCTAssertTrue(history.combinedSnapshots.isEmpty)
    }

    func testBackupHistoryInitializesFromEmptyDictionary() {
        let history = BackupHistory(dictionary: NSDictionary())

        XCTAssertNil(history.lastFullBackup)
        XCTAssertNil(history.lastIncrementalBackup)
    }

    func testBackupHistoryInitializesFromDictionaryWithBothRecords() {
        let date = Date(timeIntervalSinceReferenceDate: 6_000)
        let entryDict: NSDictionary = ["hash": "full", "date": date, "name": "Full", "imageCount": NSNumber(value: 5)]
        let snapshotDict = NSDictionary(dictionary: ["uid1": entryDict])

        let fullRecordDict: NSDictionary = [
            "date": date,
            "snapshot": snapshotDict,
            "studyCount": NSNumber(value: 1)
        ]
        let incrementalRecordDict: NSDictionary = [
            "date": date.addingTimeInterval(3600),
            "snapshot": snapshotDict,
            "studyCount": NSNumber(value: 1)
        ]
        let dict: NSDictionary = [
            "lastFullBackup": fullRecordDict,
            "lastIncrementalBackup": incrementalRecordDict
        ]

        let history = BackupHistory(dictionary: dict)

        XCTAssertNotNil(history.lastFullBackup)
        XCTAssertNotNil(history.lastIncrementalBackup)
    }

    func testBackupHistoryToDictionaryOmitsNilRecords() {
        let history = BackupHistory()
        let dict = history.toDictionary()

        XCTAssertNil(dict["lastFullBackup"])
        XCTAssertNil(dict["lastIncrementalBackup"])
    }

    func testBackupHistoryToDictionaryIncludesPresentRecords() {
        let date = Date()
        let entry = BackupSnapshotEntry(hash: "h", date: date, name: "n", imageCount: 1)
        let record = BackupRecord(date: date, snapshot: ["uid": entry], studyCount: 1)
        var history = BackupHistory()
        history.lastFullBackup = record

        let dict = history.toDictionary()

        XCTAssertNotNil(dict["lastFullBackup"])
        XCTAssertNil(dict["lastIncrementalBackup"])
    }

    func testCombinedSnapshotsMergesFullAndIncremental() {
        let date = Date()
        let fullEntry = BackupSnapshotEntry(hash: "full-hash", date: date, name: "Full Study", imageCount: 3)
        let incrementalEntry = BackupSnapshotEntry(hash: "incremental-hash", date: date, name: "New Study", imageCount: 2)

        let fullRecord = BackupRecord(date: date, snapshot: ["uid1": fullEntry], studyCount: 1)
        let incrementalRecord = BackupRecord(date: date, snapshot: ["uid2": incrementalEntry], studyCount: 1)

        var history = BackupHistory()
        history.lastFullBackup = fullRecord
        history.lastIncrementalBackup = incrementalRecord

        let combined = history.combinedSnapshots

        XCTAssertEqual(combined.count, 2)
        XCTAssertEqual(combined["uid1"]?.hash, "full-hash")
        XCTAssertEqual(combined["uid2"]?.hash, "incremental-hash")
    }

    func testCombinedSnapshotsIncrementalOverridesFullForSameUID() {
        let date = Date()
        let fullEntry = BackupSnapshotEntry(hash: "old-hash", date: date, name: "Study", imageCount: 5)
        let incrementalEntry = BackupSnapshotEntry(hash: "new-hash", date: date, name: "Study Updated", imageCount: 6)

        let fullRecord = BackupRecord(date: date, snapshot: ["uid1": fullEntry], studyCount: 1)
        let incrementalRecord = BackupRecord(date: date, snapshot: ["uid1": incrementalEntry], studyCount: 1)

        var history = BackupHistory()
        history.lastFullBackup = fullRecord
        history.lastIncrementalBackup = incrementalRecord

        let combined = history.combinedSnapshots

        XCTAssertEqual(combined.count, 1)
        XCTAssertEqual(combined["uid1"]?.hash, "new-hash")
    }

    func testCombinedSnapshotsWithOnlyFullBackup() {
        let date = Date()
        let entry = BackupSnapshotEntry(hash: "only-full", date: date, name: "Study", imageCount: 2)
        let record = BackupRecord(date: date, snapshot: ["uid1": entry], studyCount: 1)
        var history = BackupHistory()
        history.lastFullBackup = record

        let combined = history.combinedSnapshots

        XCTAssertEqual(combined.count, 1)
        XCTAssertEqual(combined["uid1"]?.hash, "only-full")
    }

    // MARK: - Codable conformance

    func testBackupSnapshotEntryIsEncodableAndDecodable() throws {
        let date = Date(timeIntervalSinceReferenceDate: 10_000)
        let original = BackupSnapshotEntry(hash: "codable", date: date, name: "CodableStudy", imageCount: 4)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(BackupSnapshotEntry.self, from: data)

        XCTAssertEqual(decoded.hash, original.hash)
        XCTAssertEqual(decoded.name, original.name)
        XCTAssertEqual(decoded.imageCount, original.imageCount)
        XCTAssertEqual(decoded.date.timeIntervalSinceReferenceDate, original.date.timeIntervalSinceReferenceDate, accuracy: 0.001)
    }

    func testBackupHistoryIsEncodableAndDecodable() throws {
        let date = Date(timeIntervalSinceReferenceDate: 20_000)
        let entry = BackupSnapshotEntry(hash: "encode-test", date: date, name: "Enc", imageCount: 1)
        let record = BackupRecord(date: date, snapshot: ["uid": entry], studyCount: 1)
        var history = BackupHistory()
        history.lastFullBackup = record

        let data = try JSONEncoder().encode(history)
        let decoded = try JSONDecoder().decode(BackupHistory.self, from: data)

        XCTAssertNotNil(decoded.lastFullBackup)
        XCTAssertNil(decoded.lastIncrementalBackup)
        XCTAssertEqual(decoded.lastFullBackup?.snapshot["uid"]?.hash, "encode-test")
    }
}
