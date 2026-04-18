import XCTest
@testable import OsiriXBackupPlugin

final class DCMTKStudySenderTests: XCTestCase {
    private let storescuPath = "/mock/storescu"

    private enum FixtureCreationError: Error {
        case fileCreationFailed(String)
    }

    private final class MockTransferProcessRunner: StorescuProcessRunning {
        var responses: [Result<String, Error>] = []
        var callCount = 0
        var lastPath: String?
        var lastArguments: [String]?

        func run(path: String, arguments: [String]) throws -> String {
            callCount += 1
            lastPath = path
            lastArguments = arguments

            if !responses.isEmpty {
                let result = responses.removeFirst()
                switch result {
                case .success(let output):
                    return output
                case .failure(let error):
                    throw error
                }
            }

            return "Success: Sent file"
        }
    }

    private var mockFileManager: MockStorescuFileManager!
    private var locatorRunner: MockStorescuProcessRunner!
    private var transferRunner: MockTransferProcessRunner!
    private var sender: DCMTKStudySender!
    private var tempDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()

        mockFileManager = MockStorescuFileManager()
        mockFileManager.existingPaths = [storescuPath]

        locatorRunner = MockStorescuProcessRunner()
        locatorRunner.validPaths = [storescuPath]

        transferRunner = MockTransferProcessRunner()
        sender = DCMTKStudySender(
            storescu: makeStorescuLocator(),
            fileManager: .default,
            processRunner: transferRunner
        )

        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DCMTKStudySenderTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDirectory)
        tempDirectory = nil
        sender = nil
        transferRunner = nil
        locatorRunner = nil
        mockFileManager = nil
        super.tearDown()
    }

    func testStorescuNotFound() {
        mockFileManager.existingPaths = []
        locatorRunner.validPaths = []
        sender = DCMTKStudySender(
            storescu: makeStorescuLocator(),
            fileManager: .default,
            processRunner: transferRunner
        )

        let study = MockDicomStudy(uid: "1.2.3.4.5", series: [])

        XCTAssertThrowsError(try sender.sendStudy(
            study,
            using: OsiriXTransferQueueItem(),
            destination: makeDestination()
        )) { error in
            guard case StudyTransferError.storescuNotFound = error else {
                XCTFail("Expected storescuNotFound, got \(error)")
                return
            }
        }
    }

    func testNoImagesToTransfer() {
        let study = MockDicomStudy(uid: "1.2.3.4.5", series: [])

        XCTAssertThrowsError(try sender.sendStudy(
            study,
            using: OsiriXTransferQueueItem(),
            destination: makeDestination()
        )) { error in
            guard case StudyTransferError.noImagesToTransfer = error else {
                XCTFail("Expected noImagesToTransfer, got \(error)")
                return
            }
        }
    }

    func testSuccessfulTransfer() throws {
        let study = try makeStudy(imageNames: ["image-1.dcm"])
        let item = OsiriXTransferQueueItem()
        let destination = makeDestination()
        let filePath = tempDirectory.appendingPathComponent("image-1.dcm").path

        let metrics = try sender.sendStudy(study, using: item, destination: destination)

        XCTAssertEqual(metrics.totalImages, 1)
        XCTAssertEqual(metrics.transferredImages, 1)
        XCTAssertEqual(item.totalImages, 1)
        XCTAssertEqual(item.transferredImages, 1)
        XCTAssertEqual(transferRunner.callCount, 1)
        XCTAssertEqual(transferRunner.lastPath, storescuPath)
        XCTAssertEqual(transferRunner.lastArguments, [
            "-v",
            "-aet", destination.callingAE,
            "-aec", destination.calledAE,
            destination.host,
            "\(destination.port)",
            filePath
        ])
    }

    func testMissingImageFileFailsExportBeforeTransfer() throws {
        let existingPath = tempDirectory.appendingPathComponent("existing.dcm").path
        let missingPath = tempDirectory.appendingPathComponent("missing.dcm").path
        guard FileManager.default.createFile(atPath: existingPath, contents: Data("existing".utf8)) else {
            XCTFail("Failed to create existing DICOM fixture at \(existingPath)")
            return
        }
        let study = MockDicomStudy(series: [
            MockDicomSeries(images: [
                MockDicomImage(uid: "existing", completePath: existingPath),
                MockDicomImage(uid: "missing", completePath: missingPath)
            ])
        ])
        let item = OsiriXTransferQueueItem()

        XCTAssertThrowsError(try sender.sendStudy(study, using: item, destination: makeDestination())) { error in
            guard case let StudyTransferError.studyExportFailed(reason) = error else {
                XCTFail("Expected studyExportFailed, got \(error)")
                return
            }

            XCTAssertTrue(reason.contains("Arquivo DICOM não encontrado"))
        }
        XCTAssertEqual(transferRunner.callCount, 0)
        XCTAssertEqual(item.totalImages, 2)
        XCTAssertEqual(item.transferredImages, 0)
    }

    func testPartialTransferFailureReportsTransferredImageCount() throws {
        let study = try makeStudy(imageNames: ["a.dcm", "b.dcm", "c.dcm"])
        let item = OsiriXTransferQueueItem()
        transferRunner.responses = [
            .success("ok"),
            .failure(StorescuProcessError.nonZeroExit(status: 1, reason: .exit, output: "failed")),
            .failure(StorescuProcessError.nonZeroExit(status: 1, reason: .exit, output: "failed"))
        ]

        XCTAssertThrowsError(try sender.sendStudy(study, using: item, destination: makeDestination())) { error in
            guard case let StudyTransferError.partialTransfer(transferred, total) = error else {
                XCTFail("Expected partialTransfer, got \(error)")
                return
            }

            XCTAssertEqual(transferred, 1)
            XCTAssertEqual(total, 3)
        }

        XCTAssertEqual(item.totalImages, 3)
        XCTAssertEqual(item.transferredImages, 1)
        XCTAssertEqual(transferRunner.callCount, 3)
    }

    func testItemProgressUpdates() throws {
        let study = try makeStudy(imageNames: ["image-1.dcm"])
        let item = OsiriXTransferQueueItem()

        XCTAssertEqual(item.totalImages, 0)
        XCTAssertEqual(item.transferredImages, 0)

        _ = try sender.sendStudy(study, using: item, destination: makeDestination())

        XCTAssertEqual(item.totalImages, 1)
        XCTAssertEqual(item.transferredImages, 1)
    }

    func testErrorMessageQuality() {
        let error = StudyTransferError.storescuNotFound
        XCTAssertNotNil(error.errorDescription)
        XCTAssertNotNil(error.recoverySuggestion)
        XCTAssertTrue(error.errorDescription?.contains("storescu") == true)
        XCTAssertTrue(error.recoverySuggestion?.contains("DCMTK") == true)

        let noImagesError = StudyTransferError.noImagesToTransfer
        XCTAssertNotNil(noImagesError.errorDescription)
        XCTAssertNotNil(noImagesError.recoverySuggestion)
    }

    private func makeStorescuLocator() -> StorescuLocator {
        StorescuLocator(environment: StorescuLocator.Environment(
            fileManager: mockFileManager,
            processRunner: locatorRunner,
            candidatePaths: [storescuPath],
            cachedPathProvider: { nil },
            updateCachedPath: { _ in },
            bundledExecutablePath: { nil }
        ))
    }

    private func makeDestination() -> StudyTransferDestination {
        StudyTransferDestination(
            host: "192.168.1.100",
            port: 104,
            callingAE: "OSIRIX",
            calledAE: "PACS"
        )
    }

    private func makeStudy(imageNames: [String]) throws -> MockDicomStudy {
        let images = try imageNames.map { imageName in
            let path = tempDirectory.appendingPathComponent(imageName).path
            guard FileManager.default.createFile(atPath: path, contents: Data(imageName.utf8)) else {
                XCTFail("Failed to create DICOM fixture at \(path)")
                throw FixtureCreationError.fileCreationFailed(path)
            }
            return MockDicomImage(uid: imageName, completePath: path)
        }

        let series = MockDicomSeries(uid: "series-1", modality: "CT", images: images)
        return MockDicomStudy(uid: "1.2.3.4.5", name: "Chest CT", modality: "CT", date: Date(), series: [series])
    }
}

final class StorescuLocatorTests: XCTestCase {
    func testResolveFindsValidExecutable() {
        let mockFileManager = MockStorescuFileManager()
        mockFileManager.existingPaths = ["/opt/homebrew/bin/storescu"]

        let mockRunner = MockStorescuProcessRunner()
        mockRunner.validPaths = ["/opt/homebrew/bin/storescu"]

        var cachedPath: String?
        let locator = StorescuLocator(environment: StorescuLocator.Environment(
            fileManager: mockFileManager,
            processRunner: mockRunner,
            candidatePaths: ["/opt/homebrew/bin/storescu", "/usr/local/bin/storescu"],
            cachedPathProvider: { cachedPath },
            updateCachedPath: { cachedPath = $0 },
            bundledExecutablePath: { nil }
        ))

        XCTAssertEqual(locator.resolve(), "/opt/homebrew/bin/storescu")
        XCTAssertEqual(cachedPath, "/opt/homebrew/bin/storescu")
        XCTAssertEqual(mockRunner.callCount, 1)
        XCTAssertEqual(mockRunner.lastPath, "/opt/homebrew/bin/storescu")
        XCTAssertEqual(mockRunner.lastArguments, ["--version"])
    }

    func testResolveReturnsNilWhenNotFound() {
        let mockFileManager = MockStorescuFileManager()
        let mockRunner = MockStorescuProcessRunner()

        let locator = StorescuLocator(environment: StorescuLocator.Environment(
            fileManager: mockFileManager,
            processRunner: mockRunner,
            candidatePaths: ["/nonexistent/storescu"],
            cachedPathProvider: { nil },
            updateCachedPath: { _ in },
            bundledExecutablePath: { nil }
        ))

        XCTAssertNil(locator.resolve())
        XCTAssertEqual(mockRunner.callCount, 0)
    }

    func testResolveUsesCachedPath() {
        let mockFileManager = MockStorescuFileManager()
        mockFileManager.existingPaths = ["/cached/storescu"]

        let mockRunner = MockStorescuProcessRunner()
        mockRunner.validPaths = ["/cached/storescu"]

        let locator = StorescuLocator(environment: StorescuLocator.Environment(
            fileManager: mockFileManager,
            processRunner: mockRunner,
            candidatePaths: ["/other/storescu"],
            cachedPathProvider: { "/cached/storescu" },
            updateCachedPath: { _ in },
            bundledExecutablePath: { nil }
        ))

        XCTAssertEqual(locator.resolve(), "/cached/storescu")
        XCTAssertEqual(mockRunner.callCount, 1)
        XCTAssertEqual(mockRunner.lastPath, "/cached/storescu")
        XCTAssertEqual(mockRunner.lastArguments, ["--version"])
    }

    func testResolvePrioritizesBundledExecutable() {
        let mockFileManager = MockStorescuFileManager()
        mockFileManager.existingPaths = ["/bundled/storescu", "/opt/homebrew/bin/storescu"]

        let mockRunner = MockStorescuProcessRunner()
        mockRunner.validPaths = ["/bundled/storescu", "/opt/homebrew/bin/storescu"]

        var updatedPath: String?
        let locator = StorescuLocator(environment: StorescuLocator.Environment(
            fileManager: mockFileManager,
            processRunner: mockRunner,
            candidatePaths: ["/opt/homebrew/bin/storescu"],
            cachedPathProvider: { nil },
            updateCachedPath: { updatedPath = $0 },
            bundledExecutablePath: { "/bundled/storescu" }
        ))

        XCTAssertEqual(locator.resolve(), "/bundled/storescu")
        XCTAssertEqual(updatedPath, "/bundled/storescu")
        XCTAssertEqual(mockRunner.callCount, 1)
        XCTAssertEqual(mockRunner.lastPath, "/bundled/storescu")
        XCTAssertEqual(mockRunner.lastArguments, ["--version"])
    }
}
