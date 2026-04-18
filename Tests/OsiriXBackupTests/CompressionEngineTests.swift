import XCTest

final class CompressionEngineTests: XCTestCase {

    private var engine: OsiriXCompressionEngine!

    override func setUp() {
        super.setUp()
        engine = OsiriXCompressionEngine()
    }

    override func tearDown() {
        engine = nil
        super.tearDown()
    }

    // MARK: - Default values

    func testDefaultPreferredCompressionIsZlib() {
        XCTAssertEqual(engine.preferredCompression, .zlib)
    }

    func testDefaultAdaptiveCompressionIsEnabled() {
        XCTAssertTrue(engine.enableAdaptiveCompression)
    }

    func testDefaultCompressionQuality() {
        XCTAssertEqual(engine.compressionQuality, 0.8, accuracy: 0.0001)
    }

    // MARK: - compress(_:with:) – no-op for .none

    func testCompressWithNoneTypeReturnsOriginalData() throws {
        let data = Data("Hello, World!".utf8)
        let result = try engine.compress(data, with: .none)
        XCTAssertEqual(result, data)
    }

    func testCompressEmptyDataReturnsEmptyData() throws {
        let result = try engine.compress(Data(), with: .zlib)
        XCTAssertTrue(result.isEmpty)
    }

    // MARK: - compress/decompress round-trip

    func testZlibRoundTripRestoresOriginalData() throws {
        let original = Data("The quick brown fox jumps over the lazy dog".utf8)
        let compressed = try engine.compress(original, with: .zlib)
        let decompressed = try engine.decompress(compressed, with: .zlib)
        XCTAssertEqual(decompressed, original)
    }

    func testLzmaRoundTripRestoresOriginalData() throws {
        let original = Data("LZMA compression round-trip test data".utf8)
        let compressed = try engine.compress(original, with: .lzma)
        let decompressed = try engine.decompress(compressed, with: .lzma)
        XCTAssertEqual(decompressed, original)
    }

    func testDecompressEmptyDataReturnsEmptyData() throws {
        let result = try engine.decompress(Data(), with: .zlib)
        XCTAssertTrue(result.isEmpty)
    }

    func testDecompressWithNoneTypeReturnsOriginalData() throws {
        let data = Data("uncompressed".utf8)
        let result = try engine.decompress(data, from: .none)
        XCTAssertEqual(result, data)
    }

    // MARK: - Unsupported types passthrough

    func testCompressWithGzipThrowsUnsupportedType() {
        let data = Data("gzip test".utf8)
        XCTAssertThrowsError(try engine.compress(data, with: .gzip))
    }

    func testCompressWithJpeg2000LosslessThrowsUnsupportedType() {
        let data = Data("jpeg2000 lossless".utf8)
        XCTAssertThrowsError(try engine.compress(data, with: .jpeg2000Lossless))
    }

    func testCompressWithJpeg2000LossyThrowsUnsupportedType() {
        let data = Data("jpeg2000 lossy".utf8)
        XCTAssertThrowsError(try engine.compress(data, with: .jpeg2000Lossy))
    }

    func testDecompressWithGzipThrowsUnsupportedType() {
        let data = Data("gzip decompress".utf8)
        XCTAssertThrowsError(try engine.decompress(data, from: .gzip))
    }

    // MARK: - optimalCompression(for:)

    func testOptimalCompressionForCTReturnsLzma() {
        engine.enableAdaptiveCompression = true
        XCTAssertEqual(engine.optimalCompression(for: "CT"), .lzma)
    }

    func testOptimalCompressionForMRReturnsLzma() {
        engine.enableAdaptiveCompression = true
        XCTAssertEqual(engine.optimalCompression(for: "MR"), .lzma)
    }

    func testOptimalCompressionForUSReturnsNone() {
        engine.enableAdaptiveCompression = true
        XCTAssertEqual(engine.optimalCompression(for: "US"), .none)
    }

    func testOptimalCompressionForXAReturnsNone() {
        engine.enableAdaptiveCompression = true
        XCTAssertEqual(engine.optimalCompression(for: "XA"), .none)
    }

    func testOptimalCompressionForUnknownModalityReturnsZlib() {
        engine.enableAdaptiveCompression = true
        XCTAssertEqual(engine.optimalCompression(for: "DX"), .zlib)
    }

    func testOptimalCompressionIsLowercaseTolerant() {
        engine.enableAdaptiveCompression = true
        XCTAssertEqual(engine.optimalCompression(for: "ct"), .lzma)
        XCTAssertEqual(engine.optimalCompression(for: "mr"), .lzma)
    }

    func testOptimalCompressionWhenAdaptiveDisabledReturnsPreferred() {
        engine.enableAdaptiveCompression = false
        engine.preferredCompression = .lzma
        XCTAssertEqual(engine.optimalCompression(for: "CT"), .lzma)
        XCTAssertEqual(engine.optimalCompression(for: "US"), .lzma)
    }

    // MARK: - estimateCompressionRatio

    func testCompressionRatioForNoneTypeIsOne() {
        let data = Data(repeating: 0xAB, count: 1_024)
        let ratio = engine.estimateCompressionRatio(for: data, type: .none)
        XCTAssertEqual(ratio, 1.0, accuracy: 0.0001)
    }

    func testCompressionRatioForEmptyDataIsOne() {
        let ratio = engine.estimateCompressionRatio(for: Data(), type: .zlib)
        XCTAssertEqual(ratio, 1.0, accuracy: 0.0001)
    }

    func testCompressionRatioForCompressibleDataIsLessThanOne() {
        // Highly compressible: all zeros
        let data = Data(repeating: 0x00, count: 4_096)
        let ratio = engine.estimateCompressionRatio(for: data, type: .zlib)
        XCTAssertLessThan(ratio, 1.0)
    }

    func testCompressionRatioIsWithinValidRange() {
        let data = Data("Some test data for compression ratio estimate".utf8)
        let ratio = engine.estimateCompressionRatio(for: data, type: .zlib)
        XCTAssertGreaterThan(ratio, 0.0)
    }

    // MARK: - shouldCompressFile

    func testShouldCompressReturnsFailForNonexistentFile() {
        let result = engine.shouldCompressFile(at: "/nonexistent/path/file.dcm")
        XCTAssertFalse(result)
    }

    func testShouldCompressReturnsFalseForAlreadyCompressedExtensions() throws {
        let tempDir = FileManager.default.temporaryDirectory
        for ext in ["jpg", "jpeg", "jp2", "zip", "gz", "png", "mp4", "dcm", "bz2", "7z", "rar", "tgz", "tar"] {
            let url = tempDir.appendingPathComponent("testfile_\(ext).\(ext)")
            // Create a file larger than 1024 bytes to pass the size check
            let data = Data(repeating: 0xAB, count: 2_048)
            try data.write(to: url)
            defer { try? FileManager.default.removeItem(at: url) }

            let result = engine.shouldCompressFile(at: url.path)
            XCTAssertFalse(result, "Expected shouldCompressFile to return false for .\(ext) files")
        }
    }

    func testShouldCompressReturnsFalseForCompoundCompressedExtension() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let url = tempDir.appendingPathComponent("testfile.tar.gz")
        let data = Data(repeating: 0xCC, count: 2_048)
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let result = engine.shouldCompressFile(at: url.path)
        XCTAssertFalse(result)
    }

    func testShouldCompressReturnsFalseForFileSmallerThan1024Bytes() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let url = tempDir.appendingPathComponent("small.dcm")
        let data = Data(repeating: 0xBB, count: 512)
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let result = engine.shouldCompressFile(at: url.path)
        XCTAssertFalse(result)
    }

    // MARK: - compressionStatistics

    func testCompressionStatisticsContainsExpectedKeys() {
        let stats = engine.compressionStatistics()

        XCTAssertNotNil(stats["preferredType"])
        XCTAssertNotNil(stats["adaptiveEnabled"])
        XCTAssertNotNil(stats["quality"])
    }

    func testCompressionStatisticsReflectsCurrentSettings() {
        engine.preferredCompression = .lzma
        engine.enableAdaptiveCompression = false
        engine.compressionQuality = 0.5

        let stats = engine.compressionStatistics()

        XCTAssertEqual(stats["preferredType"] as? String, String(OsiriXCompressionType.lzma.rawValue))
        XCTAssertEqual(stats["adaptiveEnabled"] as? Bool, false)
        XCTAssertEqual(stats["quality"] as? Double ?? 0, 0.5, accuracy: 0.0001)
    }
}
