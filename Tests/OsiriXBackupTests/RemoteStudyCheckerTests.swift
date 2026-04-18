import XCTest
@testable import OsiriXBackupPlugin

final class RemoteStudyCheckerTests: XCTestCase {
    private enum TestProcessError: LocalizedError {
        case failed

        var errorDescription: String? {
            "mock findscu failed"
        }
    }

    func testStudyExistsOnDestinationReturnsTrueWhenUIDIsPresent() {
        var capturedArguments: [String] = []

        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { "/mock/findscu" },
            failureAlertHandler: { _, _, _ in
                XCTFail("Failure alert should not be called for a successful lookup")
            },
            syncRunner: { executablePath, arguments, timeout in
                XCTAssertEqual(executablePath, "/mock/findscu")
                XCTAssertEqual(timeout, 30.0, accuracy: 0.01)
                capturedArguments = arguments
                return ProcessResult(
                    exitCode: 0,
                    terminationReason: .exit,
                    output: "# Dicom-Data-Set\n(0020,000D) UI [1.2.3.4.5]",
                    error: ""
                )
            }
        )

        XCTAssertTrue(checker.studyExistsOnDestination(studyUID: "1.2.3.4.5"))
        XCTAssertTrue(capturedArguments.contains("pacs.example.com"))
        XCTAssertTrue(capturedArguments.contains("104"))
        XCTAssertTrue(capturedArguments.contains("StudyInstanceUID=1.2.3.4.5"))
    }

    func testStudyExistsOnDestinationTriggersFailureAlertForNonZeroExit() {
        var capturedFailure: (Int32, Process.TerminationReason, String)?

        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { "/mock/findscu" },
            failureAlertHandler: { status, reason, output in
                capturedFailure = (status, reason, output)
            },
            syncRunner: { _, _, _ in
                ProcessResult(
                    exitCode: 2,
                    terminationReason: .exit,
                    output: "",
                    error: "Association rejected"
                )
            }
        )

        XCTAssertFalse(checker.studyExistsOnDestination(studyUID: "1.2.3.4.5"))
        XCTAssertEqual(capturedFailure?.0, 2)
        XCTAssertEqual(capturedFailure?.1, .exit)
        XCTAssertEqual(capturedFailure?.2, "Association rejected")
    }

    func testStudyExistsOnDestinationReportsMissingFindscu() {
        var capturedFailure: String?

        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { nil },
            failureAlertHandler: { _, _, output in
                capturedFailure = output
            },
            syncRunner: { _, _, _ in
                XCTFail("sync runner should not be called without findscu")
                return ProcessResult(exitCode: 0, terminationReason: .exit, output: "", error: "")
            }
        )

        XCTAssertFalse(checker.studyExistsOnDestination(studyUID: "1.2.3.4.5"))
        XCTAssertTrue(capturedFailure?.contains("findscu executable could not be resolved") ?? false)
    }

    func testStudyExistsWithCountCheckReportsMissingFindscu() {
        var capturedFailure: String?

        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { nil },
            failureAlertHandler: { _, _, output in
                capturedFailure = output
            },
            syncRunner: { _, _, _ in
                XCTFail("sync runner should not be called without findscu")
                return ProcessResult(exitCode: 0, terminationReason: .exit, output: "", error: "")
            }
        )

        XCTAssertFalse(checker.studyExistsWithCountCheck(studyUID: "1.2.3.4.5"))
        XCTAssertTrue(capturedFailure?.contains("findscu executable could not be resolved") ?? false)
    }

    func testStudyExistsOnDestinationReportsThrownSyncError() {
        var capturedFailure: String?

        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { "/mock/findscu" },
            failureAlertHandler: { _, _, output in
                capturedFailure = output
            },
            syncRunner: { _, _, _ in
                throw TestProcessError.failed
            }
        )

        XCTAssertFalse(checker.studyExistsOnDestination(studyUID: "1.2.3.4.5"))
        XCTAssertTrue(capturedFailure?.contains("mock findscu failed") ?? false)
    }

    func testStudyExistsOnDestinationDoesNotTreatEchoedRequestUIDAsMatch() {
        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { "/mock/findscu" },
            failureAlertHandler: { _, _, _ in
                XCTFail("Failure alert should not be called for successful no-match responses")
            },
            syncRunner: { _, _, _ in
                ProcessResult(
                    exitCode: 0,
                    terminationReason: .exit,
                    output: "Request Parameters:\nStudyInstanceUID=1.2.3.4.5\nReceived 0 matches",
                    error: ""
                )
            }
        )

        XCTAssertFalse(checker.studyExistsOnDestination(studyUID: "1.2.3.4.5"))
    }

    func testStudyExistsOnDestinationDoesNotTreatTerminalNoDatasetResponseAsMatch() {
        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { "/mock/findscu" },
            failureAlertHandler: { _, _, _ in
                XCTFail("Failure alert should not be called for successful no-match responses")
            },
            syncRunner: { _, _, _ in
                ProcessResult(
                    exitCode: 0,
                    terminationReason: .exit,
                    output: "I: Received Find Response 1\nI: C-FIND-RSP: Data Set: none",
                    error: ""
                )
            }
        )

        XCTAssertFalse(checker.studyExistsOnDestination(studyUID: "1.2.3.4.5"))
    }

    func testStudyExistsOnDestinationAsyncReturnsTrueWhenUIDIsPresent() {
        let expectation = expectation(description: "async uid lookup")

        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { "/mock/findscu" },
            failureAlertHandler: { _, _, _ in },
            asyncRunner: { _, _, _, completion in
                completion(.success(ProcessResult(
                    exitCode: 0,
                    terminationReason: .exit,
                    output: "# Dicom-Data-Set\n(0020,000D) UI [1.2.840.113619]",
                    error: ""
                )))
            }
        )

        checker.studyExistsOnDestinationAsync(studyUID: "1.2.840.113619") { exists in
            XCTAssertTrue(exists)
            expectation.fulfill()
        }

        wait(for: [expectation], timeout: 1.0)
    }

    func testStudyExistsOnDestinationAsyncReportsFailure() {
        let expectation = expectation(description: "async uid lookup failure")
        var capturedFailure: String?

        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { "/mock/findscu" },
            failureAlertHandler: { _, _, output in
                capturedFailure = output
            },
            asyncRunner: { _, _, _, completion in
                completion(.failure(TestProcessError.failed))
            }
        )

        checker.studyExistsOnDestinationAsync(studyUID: "1.2.840.113619") { exists in
            XCTAssertFalse(exists)
            expectation.fulfill()
        }

        wait(for: [expectation], timeout: 1.0)
        XCTAssertTrue(capturedFailure?.contains("mock findscu failed") ?? false)
    }

    func testStudyExistsWithCountCheckReturnsTrueForDatasetMarker() {
        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { "/mock/findscu" },
            failureAlertHandler: { _, _, _ in
                XCTFail("Failure alert should not be called for a successful lookup")
            },
            syncRunner: { _, _, _ in
                ProcessResult(
                    exitCode: 0,
                    terminationReason: .exit,
                    output: "# Dicom-Data-Set\n(0020,1200) IS [5]",
                    error: ""
                )
            }
        )

        XCTAssertTrue(checker.studyExistsWithCountCheck(studyUID: "1.2.3.4.5"))
    }

    func testStudyExistsWithCountCheckReturnsFalseForNoMatch() {
        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { "/mock/findscu" },
            failureAlertHandler: { _, _, _ in
                XCTFail("Failure alert should not be called for successful no-match responses")
            },
            syncRunner: { _, _, _ in
                ProcessResult(
                    exitCode: 0,
                    terminationReason: .exit,
                    output: "Received 0 matches",
                    error: ""
                )
            }
        )

        XCTAssertFalse(checker.studyExistsWithCountCheck(studyUID: "1.2.3.4.5"))
    }

    func testStudyExistsWithCountCheckAsyncReturnsTrueForDatasetMarker() {
        let expectation = expectation(description: "async count-check lookup")

        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { "/mock/findscu" },
            failureAlertHandler: { _, _, _ in },
            asyncRunner: { _, _, _, completion in
                completion(.success(ProcessResult(
                    exitCode: 0,
                    terminationReason: .exit,
                    output: "# Dicom-Data-Set\n(0020,1200) IS [5]",
                    error: ""
                )))
            }
        )

        checker.studyExistsWithCountCheckAsync(studyUID: "1.2.3.4.5") { exists in
            XCTAssertTrue(exists)
            expectation.fulfill()
        }

        wait(for: [expectation], timeout: 1.0)
    }

    func testStudyExistsWithCountCheckAsyncReportsFailure() {
        let expectation = expectation(description: "async count-check failure")
        var capturedFailure: String?

        let checker = RemoteStudyChecker(
            hostAddress: "pacs.example.com",
            portNumber: 104,
            aeTitle: "LOCAL_AE",
            aeDestination: "REMOTE_AE",
            findscuResolver: { "/mock/findscu" },
            failureAlertHandler: { _, _, output in
                capturedFailure = output
            },
            asyncRunner: { _, _, _, completion in
                completion(.failure(TestProcessError.failed))
            }
        )

        checker.studyExistsWithCountCheckAsync(studyUID: "1.2.3.4.5") { exists in
            XCTAssertFalse(exists)
            expectation.fulfill()
        }

        wait(for: [expectation], timeout: 1.0)
        XCTAssertTrue(capturedFailure?.contains("mock findscu failed") ?? false)
    }
}
