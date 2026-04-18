import XCTest
@testable import OsiriXBackupPlugin

final class DeduplicationEngineTests: XCTestCase {

    private var engine: OsiriXDeduplicationEngine!
    private var databaseURL: URL!

    private struct AdapterImage: DicomImageAdapter {
        let completePath: String
    }

    private struct AdapterSeries: DicomSeriesAdapter {
        let images: [any DicomImageAdapter]
    }

    private struct AdapterStudy: DicomStudyAdapter {
        let series: [any DicomSeriesAdapter]
    }

    override func setUp() {
        super.setUp()
        databaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("fingerprint_db_\(UUID().uuidString)")
            .appendingPathExtension("plist")
        try? FileManager.default.removeItem(at: databaseURL)
        engine = OsiriXDeduplicationEngine(databaseURL: databaseURL)
        engine.rebuildFingerprintDatabase()
    }

    override func tearDown() {
        engine = nil
        try? FileManager.default.removeItem(at: databaseURL)
        databaseURL = nil
        super.tearDown()
    }

    // MARK: - Initialization defaults

    func testDefaultBlockLevelDedupIsEnabled() {
        XCTAssertTrue(engine.enableBlockLevelDedup)
    }

    func testDefaultBlockSizeIs4096() {
        XCTAssertEqual(engine.blockSize, 4_096)
    }

    // MARK: - generateFingerprint

    func testFingerprintForSameDataIsConsistent() {
        let data = Data("consistent fingerprint test".utf8)
        let fp1 = engine.generateFingerprint(for: data)
        let fp2 = engine.generateFingerprint(for: data)
        XCTAssertEqual(fp1, fp2)
    }

    func testFingerprintForDifferentDataDiffers() {
        let data1 = Data("fingerprint-a".utf8)
        let data2 = Data("fingerprint-b".utf8)
        let fp1 = engine.generateFingerprint(for: data1)
        let fp2 = engine.generateFingerprint(for: data2)
        XCTAssertNotEqual(fp1, fp2)
    }

    func testFingerprintIsHexString() {
        let data = Data("hex test".utf8)
        let fp = engine.generateFingerprint(for: data)
        let hexCharacters = CharacterSet(charactersIn: "0123456789abcdef")
        XCTAssertTrue(fp.unicodeScalars.allSatisfy { hexCharacters.contains($0) },
                      "Fingerprint '\(fp)' should be a hex string")
    }

    func testFingerprintIsNotEmpty() {
        let data = Data("not empty".utf8)
        let fp = engine.generateFingerprint(for: data)
        XCTAssertFalse(fp.isEmpty)
    }

    func testFileFingerprintMatchesDataFingerprint() throws {
        let data = Data("file fingerprint equivalence".utf8)
        let url = try writeTemporaryFile(data: data)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertEqual(engine.generateFingerprint(forFileAt: url.path), engine.generateFingerprint(for: data))
    }

    func testLargeFileFingerprintMatchesDataFingerprint() throws {
        let data = Data(repeating: 0x5A, count: (10 * 1024 * 1024) + 1)
        let url = try writeTemporaryFile(data: data)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertEqual(engine.generateFingerprint(forFileAt: url.path), engine.generateFingerprint(for: data))
    }

    // MARK: - isDuplicate

    func testIsDuplicateReturnsFalseForNonexistentFile() {
        let result = engine.isDuplicate("/nonexistent/path/file.dcm")
        XCTAssertFalse(result)
    }

    func testIsDuplicateReturnsFalseForFirstOccurrence() throws {
        let url = try writeTemporaryFile(content: "unique content 1")
        defer { try? FileManager.default.removeItem(at: url) }

        // Fresh engine – file has not been registered
        XCTAssertFalse(engine.isDuplicate(url.path))
    }

    func testIsDuplicateReturnsTrueAfterFingerprintRegistered() throws {
        let content = Data("duplicate detection test content".utf8)
        let url = try writeTemporaryFile(data: content)
        defer { try? FileManager.default.removeItem(at: url) }

        let fingerprint = engine.generateFingerprint(for: content)
        engine.registerFingerprint(fingerprint: fingerprint, path: url.path)

        XCTAssertTrue(engine.isDuplicate(url.path))
    }

    // MARK: - findDuplicates

    func testFindDuplicatesReturnsOnlyKnownDuplicates() throws {
        let known = Data("known duplicate content".utf8)
        let url1 = try writeTemporaryFile(data: known)
        let url2 = try writeTemporaryFile(content: "unique content xyz")
        defer {
            try? FileManager.default.removeItem(at: url1)
            try? FileManager.default.removeItem(at: url2)
        }

        let fp = engine.generateFingerprint(for: known)
        engine.registerFingerprint(fingerprint: fp, path: url1.path)

        let duplicates = engine.findDuplicates([url1.path, url2.path])

        XCTAssertEqual(duplicates.count, 1)
        XCTAssertEqual(duplicates.first, url1.path)
    }

    func testFindDuplicatesReturnsEmptyArrayForNoMatches() throws {
        let url = try writeTemporaryFile(content: "no known fingerprints here")
        defer { try? FileManager.default.removeItem(at: url) }

        let duplicates = engine.findDuplicates([url.path])
        XCTAssertTrue(duplicates.isEmpty)
    }

    func testFindDuplicatesWithEmptyInputReturnsEmpty() {
        let duplicates = engine.findDuplicates([])
        XCTAssertTrue(duplicates.isEmpty)
    }

    func testAsyncDuplicateAPIsMirrorSynchronousBehavior() async throws {
        let content = Data("async duplicate content".utf8)
        let url = try writeTemporaryFile(data: content)
        defer { try? FileManager.default.removeItem(at: url) }

        let fingerprint = await engine.registerFingerprintAsync(for: url)
        let duplicate = await engine.isDuplicateAsync(url.path)
        let duplicates = await engine.findDuplicatesAsync([url.path])

        XCTAssertEqual(fingerprint, engine.generateFingerprint(for: content))
        XCTAssertTrue(duplicate)
        XCTAssertEqual(duplicates, [url.path])
    }

    // MARK: - calculateDeduplicationRatio

    func testDeduplicationRatioIsZeroBeforeProcessing() {
        // Fresh rebuild ensures zero state
        engine.rebuildFingerprintDatabase()
        let ratio = engine.calculateDeduplicationRatio()
        XCTAssertEqual(ratio, 0.0, accuracy: 0.0001)
    }

    func testDeduplicationRatioIsWithinValidRange() {
        let ratio = engine.calculateDeduplicationRatio()
        XCTAssertGreaterThanOrEqual(ratio, 0.0)
        XCTAssertLessThanOrEqual(ratio, 1.0)
    }

    // MARK: - deduplicateStudy

    func testDeduplicateStudyCountsDuplicatesAndUpdatesStatistics() throws {
        let duplicateData = Data("duplicate image payload".utf8)
        let duplicateURL = try writeTemporaryFile(data: duplicateData)
        let uniqueURL = try writeTemporaryFile(content: "unique image payload")
        defer {
            try? FileManager.default.removeItem(at: duplicateURL)
            try? FileManager.default.removeItem(at: uniqueURL)
        }

        let duplicateFingerprint = engine.generateFingerprint(for: duplicateData)
        engine.registerFingerprint(fingerprint: duplicateFingerprint, path: "/previous/duplicate.dcm")

        let study = MockDicomStudy(series: [
            MockDicomSeries(images: [
                MockDicomImage(completePath: duplicateURL.path),
                MockDicomImage(completePath: uniqueURL.path)
            ])
        ])

        let duplicateCount = engine.deduplicateStudy(study)
        let stats = engine.deduplicationStatistics()

        XCTAssertEqual(duplicateCount, 1)
        XCTAssertEqual(stats["totalItemsProcessed"] as? UInt, 2)
        XCTAssertEqual(stats["duplicateItemsDetected"] as? UInt, 1)
        XCTAssertEqual(stats["fingerprintCount"] as? Int, 2)
        XCTAssertTrue(engine.isDuplicate(duplicateURL.path))
        XCTAssertTrue(engine.isDuplicate(uniqueURL.path))
    }

    func testDeduplicateStudyAcceptsTypedAdapter() throws {
        let duplicateData = Data("typed duplicate image payload".utf8)
        let duplicateURL = try writeTemporaryFile(data: duplicateData)
        let uniqueURL = try writeTemporaryFile(content: "typed unique image payload")
        defer {
            try? FileManager.default.removeItem(at: duplicateURL)
            try? FileManager.default.removeItem(at: uniqueURL)
        }

        engine.registerFingerprint(fingerprint: engine.generateFingerprint(for: duplicateData), path: "/previous/typed-duplicate.dcm")
        let study = AdapterStudy(series: [
            AdapterSeries(images: [
                AdapterImage(completePath: duplicateURL.path),
                AdapterImage(completePath: uniqueURL.path)
            ])
        ])

        let duplicateCount = engine.deduplicateStudy(study)

        XCTAssertEqual(duplicateCount, 1)
        XCTAssertTrue(engine.isDuplicate(uniqueURL.path))
    }

    func testDeduplicateStudyAsyncAcceptsTypedAdapter() async throws {
        let url = try writeTemporaryFile(content: "async typed image payload")
        defer { try? FileManager.default.removeItem(at: url) }

        let study = AdapterStudy(series: [
            AdapterSeries(images: [AdapterImage(completePath: url.path)])
        ])

        let duplicateCount = await engine.deduplicateStudyAsync(study)

        XCTAssertEqual(duplicateCount, 0)
        XCTAssertTrue(engine.isDuplicate(url.path))
    }

    func testDeduplicateStudyCountsFailedFingerprintAsInspected() {
        let study = AdapterStudy(series: [
            AdapterSeries(images: [AdapterImage(completePath: "/missing/nonexistent.dcm")])
        ])

        let duplicateCount = engine.deduplicateStudy(study)
        let stats = engine.deduplicationStatistics()

        XCTAssertEqual(duplicateCount, 0)
        XCTAssertEqual(stats["totalItemsProcessed"] as? UInt, 1)
        XCTAssertEqual(stats["duplicateItemsDetected"] as? UInt, 0)
        XCTAssertEqual(stats["fingerprintCount"] as? Int, 0)
    }

    // MARK: - rebuildFingerprintDatabase

    func testRebuildFingerprintDatabaseReloadsPersistedEntries() {
        let data = Data("test".utf8)
        let fp = engine.generateFingerprint(for: data)
        engine.registerFingerprint(fingerprint: fp, path: "/some/path")

        engine.rebuildFingerprintDatabase()

        XCTAssertEqual(engine.fingerprintDatabase.count, 1)
        XCTAssertEqual(engine.fingerprintDatabase[fp] as? String, "/some/path")
    }

    // MARK: - deduplicationStatistics

    func testDeduplicationStatisticsContainsExpectedKeys() {
        let stats = engine.deduplicationStatistics()

        XCTAssertNotNil(stats["fingerprintCount"])
        XCTAssertNotNil(stats["totalItemsProcessed"])
        XCTAssertNotNil(stats["duplicateItemsDetected"])
        XCTAssertNotNil(stats["deduplicationRatio"])
        XCTAssertNotNil(stats["blockLevelEnabled"])
        XCTAssertNotNil(stats["blockSize"])
    }

    func testDeduplicationStatisticsReflectsCurrentSettings() {
        engine.enableBlockLevelDedup = false
        engine.blockSize = 8_192

        let stats = engine.deduplicationStatistics()

        XCTAssertEqual(stats["blockLevelEnabled"] as? Bool, false)
        XCTAssertEqual(stats["blockSize"] as? UInt, 8_192)
    }

    func testDeduplicationStatisticsFingerprintCountMatchesDatabaseSize() {
        let data1 = Data("stats-test-1".utf8)
        let data2 = Data("stats-test-2".utf8)
        engine.registerFingerprint(fingerprint: engine.generateFingerprint(for: data1), path: "/path/1")
        engine.registerFingerprint(fingerprint: engine.generateFingerprint(for: data2), path: "/path/2")

        let stats = engine.deduplicationStatistics()
        XCTAssertEqual(stats["fingerprintCount"] as? Int, 2)
    }

    // MARK: - Helpers

    private func writeTemporaryFile(content: String) throws -> URL {
        return try writeTemporaryFile(data: Data(content.utf8))
    }

    private func writeTemporaryFile(data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("tmp")
        try data.write(to: url)
        return url
    }
}
