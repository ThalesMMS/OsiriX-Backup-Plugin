import XCTest
@testable import OsiriXBackupPlugin

final class DCMTKStudySenderTests: XCTestCase {

    // MARK: - Mock Classes

    class MockStorescuLocator: StorescuLocator {
        var resolveResult: String?
        var resolveCallCount = 0

        override func resolve() -> String? {
            resolveCallCount += 1
            return resolveResult
        }

        override func testExecutable(at path: String) -> Bool {
            return path == "/mock/storescu"
        }
    }

    class MockStorescuProcessRunner: StorescuProcessRunning {
        var shouldSucceed = true
        var callCount = 0
        var lastArguments: [String]?

        func run(path: String, arguments: [String]) throws -> String {
            callCount += 1
            lastArguments = arguments

            if !shouldSucceed {
                throw StorescuProcessError.nonZeroExit(
                    status: 1,
                    reason: .exit,
                    output: "Connection failed"
                )
            }

            return "Success: Sent file"
        }
    }

    class MockStudy: DicomStudy {
        var mockStudyInstanceUID: String?
        var mockSeries: [Any] = []

        override var studyInstanceUID: String? {
            return mockStudyInstanceUID
        }

        override func value(forKey key: String) -> Any? {
            switch key {
            case "studyInstanceUID":
                return mockStudyInstanceUID
            case "series":
                return NSSet(array: mockSeries)
            default:
                return nil
            }
        }
    }

    class MockSeries: DicomSeries {
        var mockImages: [Any] = []

        override func value(forKey key: String) -> Any? {
            if key == "images" {
                return NSSet(array: mockImages)
            }
            return nil
        }
    }

    class MockImage: NSObject {
        var completePath: String

        init(path: String) {
            self.completePath = path
            super.init()
        }

        override func value(forKey key: String) -> Any? {
            if key == "completePath" {
                return completePath
            }
            return nil
        }
    }

    // MARK: - Test Setup

    var mockLocator: MockStorescuLocator!
    var mockRunner: MockStorescuProcessRunner!
    var sender: DCMTKStudySender!
    var tempDirectory: URL!

    override func setUp() {
        super.setUp()

        // Create mock locator with valid path
        let env = StorescuLocator.Environment(
            fileManager: .default,
            processRunner: DefaultStorescuProcessRunner(),
            candidatePaths: ["/mock/storescu"],
            cachedPathProvider: { "/mock/storescu" },
            updateCachedPath: { _ in },
            bundledExecutablePath: { nil }
        )
        mockLocator = MockStorescuLocator(environment: env)
        mockLocator.resolveResult = "/mock/storescu"

        mockRunner = MockStorescuProcessRunner()
        sender = DCMTKStudySender(
            storescu: mockLocator,
            fileManager: .default,
            processRunner: mockRunner
        )

        // Create temporary directory for test files
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DCMTKStudySenderTests_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        // Clean up temp directory
        try? FileManager.default.removeItem(at: tempDirectory)
        super.tearDown()
    }

    // MARK: - Tests

    func testStorescuNotFound() {
        mockLocator.resolveResult = nil

        let study = MockStudy()
        study.mockStudyInstanceUID = "1.2.3.4.5"

        let item = OsiriXTransferQueueItem()
        let destination = StudyTransferDestination(
            host: "192.168.1.100",
            port: 104,
            callingAE: "OSIRIX",
            calledAE: "PACS"
        )

        XCTAssertThrowsError(try sender.sendStudy(study, using: item, destination: destination)) { error in
            if let studyError = error as? StudyTransferError,
               case .storescuNotFound = studyError {
                // Expected error
            } else {
                XCTFail("Expected StorescuNotFound error, got \(error)")
            }
        }
    }

    func testNoImagesToTransfer() {
        let study = MockStudy()
        study.mockStudyInstanceUID = "1.2.3.4.5"
        study.mockSeries = [] // No series

        let item = OsiriXTransferQueueItem()
        let destination = StudyTransferDestination(
            host: "192.168.1.100",
            port: 104,
            callingAE: "OSIRIX",
            calledAE: "PACS"
        )

        XCTAssertThrowsError(try sender.sendStudy(study, using: item, destination: destination)) { error in
            if let studyError = error as? StudyTransferError,
               case .noImagesToTransfer = studyError {
                // Expected error
            } else {
                XCTFail("Expected NoImagesToTransfer error, got \(error)")
            }
        }
    }

    func testSuccessfulTransfer() throws {
        // Create mock study with images
        let imagePath = tempDirectory.appendingPathComponent("test.dcm").path
        FileManager.default.createFile(atPath: imagePath, contents: Data("test".utf8))

        let image = MockImage(path: imagePath)
        let series = MockSeries()
        series.mockImages = [image]

        let study = MockStudy()
        study.mockStudyInstanceUID = "1.2.3.4.5"
        study.mockSeries = [series]

        let item = OsiriXTransferQueueItem()
        let destination = StudyTransferDestination(
            host: "192.168.1.100",
            port: 104,
            callingAE: "OSIRIX",
            calledAE: "PACS"
        )

        mockRunner.shouldSucceed = true

        let metrics = try sender.sendStudy(study, using: item, destination: destination)

        XCTAssertEqual(metrics.totalImages, 1)
        XCTAssertEqual(metrics.transferredImages, 1)
        XCTAssertEqual(mockRunner.callCount, 1)

        // Verify correct arguments were passed
        XCTAssertNotNil(mockRunner.lastArguments)
        XCTAssertTrue(mockRunner.lastArguments!.contains("-aet"))
        XCTAssertTrue(mockRunner.lastArguments!.contains("OSIRIX"))
        XCTAssertTrue(mockRunner.lastArguments!.contains("-aec"))
        XCTAssertTrue(mockRunner.lastArguments!.contains("PACS"))
        XCTAssertTrue(mockRunner.lastArguments!.contains("192.168.1.100"))
        XCTAssertTrue(mockRunner.lastArguments!.contains("104"))
    }

    func testPartialTransferFailure() throws {
        // Create multiple mock images
        var images: [MockImage] = []
        for i in 0..<3 {
            let imagePath = tempDirectory.appendingPathComponent("test\(i).dcm").path
            FileManager.default.createFile(atPath: imagePath, contents: Data("test\(i)".utf8))
            images.append(MockImage(path: imagePath))
        }

        let series = MockSeries()
        series.mockImages = images

        let study = MockStudy()
        study.mockStudyInstanceUID = "1.2.3.4.5"
        study.mockSeries = [series]

        let item = OsiriXTransferQueueItem()
        let destination = StudyTransferDestination(
            host: "192.168.1.100",
            port: 104,
            callingAE: "OSIRIX",
            calledAE: "PACS"
        )

        // Fail after first image
        var callNumber = 0
        mockRunner.shouldSucceed = true
        let originalRun = mockRunner.run
        mockRunner.run = { path, args in
            callNumber += 1
            if callNumber > 1 {
                throw StorescuProcessError.nonZeroExit(status: 1, reason: .exit, output: "Failed")
            }
            return try originalRun(path, args)
        }

        XCTAssertThrowsError(try sender.sendStudy(study, using: item, destination: destination)) { error in
            if let studyError = error as? StudyTransferError,
               case .partialTransfer(let transferred, let total) = studyError {
                XCTAssertEqual(transferred, 1)
                XCTAssertEqual(total, 3)
            } else {
                XCTFail("Expected PartialTransfer error, got \(error)")
            }
        }
    }

    func testItemProgressUpdates() throws {
        let imagePath = tempDirectory.appendingPathComponent("test.dcm").path
        FileManager.default.createFile(atPath: imagePath, contents: Data("test".utf8))

        let image = MockImage(path: imagePath)
        let series = MockSeries()
        series.mockImages = [image]

        let study = MockStudy()
        study.mockStudyInstanceUID = "1.2.3.4.5"
        study.mockSeries = [series]

        let item = OsiriXTransferQueueItem()
        XCTAssertEqual(item.totalImages, 0)
        XCTAssertEqual(item.transferredImages, 0)

        let destination = StudyTransferDestination(
            host: "192.168.1.100",
            port: 104,
            callingAE: "OSIRIX",
            calledAE: "PACS"
        )

        _ = try sender.sendStudy(study, using: item, destination: destination)

        XCTAssertEqual(item.totalImages, 1)
        XCTAssertEqual(item.transferredImages, 1)
    }

    func testErrorMessageQuality() {
        let error = StudyTransferError.storescuNotFound
        XCTAssertNotNil(error.errorDescription)
        XCTAssertNotNil(error.recoverySuggestion)
        XCTAssertTrue(error.errorDescription!.contains("storescu"))
        XCTAssertTrue(error.recoverySuggestion!.contains("DCMTK"))

        let noImagesError = StudyTransferError.noImagesToTransfer
        XCTAssertNotNil(noImagesError.errorDescription)
        XCTAssertNotNil(noImagesError.recoverySuggestion)
    }
}

// MARK: - StorescuLocator Tests

final class StorescuLocatorTests: XCTestCase {

    class MockFileManager: FileManager {
        var existingPaths: Set<String> = []

        override func isExecutableFile(atPath path: String) -> Bool {
            return existingPaths.contains(path)
        }
    }

    class MockProcessRunner: StorescuProcessRunning {
        var validPaths: Set<String> = []

        func run(path: String, arguments: [String]) throws -> String {
            if validPaths.contains(path) {
                return "storescu: DCMTK 3.6.7"
            }
            throw StorescuProcessError.nonZeroExit(status: 1, reason: .exit, output: "")
        }
    }

    func testResolveFindsValidExecutable() {
        let mockFileManager = MockFileManager()
        mockFileManager.existingPaths = ["/opt/homebrew/bin/storescu"]

        let mockRunner = MockProcessRunner()
        mockRunner.validPaths = ["/opt/homebrew/bin/storescu"]

        var cachedPath: String?
        let environment = StorescuLocator.Environment(
            fileManager: mockFileManager,
            processRunner: mockRunner,
            candidatePaths: ["/opt/homebrew/bin/storescu", "/usr/local/bin/storescu"],
            cachedPathProvider: { cachedPath },
            updateCachedPath: { cachedPath = $0 },
            bundledExecutablePath: { nil }
        )

        let locator = StorescuLocator(environment: environment)
        let result = locator.resolve()

        XCTAssertEqual(result, "/opt/homebrew/bin/storescu")
        XCTAssertEqual(cachedPath, "/opt/homebrew/bin/storescu")
    }

    func testResolveReturnsNilWhenNotFound() {
        let mockFileManager = MockFileManager()
        let mockRunner = MockProcessRunner()

        let environment = StorescuLocator.Environment(
            fileManager: mockFileManager,
            processRunner: mockRunner,
            candidatePaths: ["/nonexistent/storescu"],
            cachedPathProvider: { nil },
            updateCachedPath: { _ in },
            bundledExecutablePath: { nil }
        )

        let locator = StorescuLocator(environment: environment)
        let result = locator.resolve()

        XCTAssertNil(result)
    }

    func testResolveUsesCachedPath() {
        let mockFileManager = MockFileManager()
        mockFileManager.existingPaths = ["/cached/storescu"]

        let mockRunner = MockProcessRunner()
        mockRunner.validPaths = ["/cached/storescu"]

        let environment = StorescuLocator.Environment(
            fileManager: mockFileManager,
            processRunner: mockRunner,
            candidatePaths: ["/other/storescu"],
            cachedPathProvider: { "/cached/storescu" },
            updateCachedPath: { _ in },
            bundledExecutablePath: { nil }
        )

        let locator = StorescuLocator(environment: environment)
        let result = locator.resolve()

        XCTAssertEqual(result, "/cached/storescu")
    }

    func testResolvePrioritizesBundledExecutable() {
        let mockFileManager = MockFileManager()
        mockFileManager.existingPaths = [
            "/bundled/storescu",
            "/opt/homebrew/bin/storescu"
        ]

        let mockRunner = MockProcessRunner()
        mockRunner.validPaths = mockFileManager.existingPaths

        var updatedPath: String?
        let environment = StorescuLocator.Environment(
            fileManager: mockFileManager,
            processRunner: mockRunner,
            candidatePaths: ["/opt/homebrew/bin/storescu"],
            cachedPathProvider: { nil },
            updateCachedPath: { updatedPath = $0 },
            bundledExecutablePath: { "/bundled/storescu" }
        )

        let locator = StorescuLocator(environment: environment)
        let result = locator.resolve()

        XCTAssertEqual(result, "/bundled/storescu")
        XCTAssertEqual(updatedPath, "/bundled/storescu")
    }
}
