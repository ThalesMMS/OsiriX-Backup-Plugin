import XCTest
@testable import OsiriXBackupPlugin

final class AsyncProcessRunnerTests: XCTestCase {

    // MARK: - Synchronous Tests

    func testRunSynchronouslySucceeds() throws {
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/echo",
            arguments: ["Hello", "World"],
            timeout: 5.0
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertTrue(result.output.contains("Hello World"))
    }

    func testRunSynchronouslyWithNonZeroExit() throws {
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/sh",
            arguments: ["-c", "exit 42"],
            timeout: 5.0
        )

        XCTAssertFalse(result.success)
        XCTAssertEqual(result.exitCode, 42)
    }

    func testRunSynchronouslyWithStderr() throws {
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/sh",
            arguments: ["-c", "echo 'Error message' >&2"],
            timeout: 5.0
        )

        XCTAssertTrue(result.success)
        XCTAssertTrue(result.error.contains("Error message"))
        XCTAssertFalse(result.combinedOutput.isEmpty)
    }

    func testRunSynchronouslyWithBothOutputs() throws {
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/sh",
            arguments: ["-c", "echo 'stdout'; echo 'stderr' >&2"],
            timeout: 5.0
        )

        XCTAssertTrue(result.success)
        XCTAssertTrue(result.output.contains("stdout"))
        XCTAssertTrue(result.error.contains("stderr"))
        XCTAssertTrue(result.combinedOutput.contains("stdout"))
        XCTAssertTrue(result.combinedOutput.contains("stderr"))
    }

    func testRunSynchronouslyTimeout() {
        // This test verifies that timeout works
        XCTAssertThrowsError(try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/sleep",
            arguments: ["10"],
            timeout: 0.5
        )) { error in
            if let processError = error as? AsyncProcessRunner.ProcessError,
               case .timeout(let timeout, _) = processError {
                XCTAssertEqual(timeout, 0.5, accuracy: 0.1)
            } else {
                XCTFail("Expected timeout error, got \(error)")
            }
        }
    }

    func testRunSynchronouslyInvalidExecutable() {
        XCTAssertThrowsError(try AsyncProcessRunner.runSynchronously(
            executablePath: "/nonexistent/executable",
            arguments: [],
            timeout: 5.0
        )) { error in
            if let processError = error as? AsyncProcessRunner.ProcessError,
               case .executionFailed = processError {
                // Expected error
            } else {
                XCTFail("Expected executionFailed error, got \(error)")
            }
        }
    }

    func testProcessResultSuccess() throws {
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/echo",
            arguments: ["test"],
            timeout: 5.0
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.exitCode, 0)
    }

    func testProcessResultFailure() throws {
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/sh",
            arguments: ["-c", "exit 1"],
            timeout: 5.0
        )

        XCTAssertFalse(result.success)
        XCTAssertNotEqual(result.exitCode, 0)
    }

    func testCombinedOutputWithOnlyStdout() throws {
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/echo",
            arguments: ["stdout only"],
            timeout: 5.0
        )

        XCTAssertTrue(result.combinedOutput.contains("stdout only"))
        XCTAssertEqual(result.combinedOutput, result.output)
    }

    func testCombinedOutputWithOnlyStderr() throws {
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/sh",
            arguments: ["-c", "echo 'stderr only' >&2"],
            timeout: 5.0
        )

        XCTAssertTrue(result.combinedOutput.contains("stderr only"))
        XCTAssertEqual(result.combinedOutput, result.error)
    }

    // MARK: - Asynchronous Tests

    func testRunAsyncSucceeds() {
        let expectation = XCTestExpectation(description: "Async process completes")

        AsyncProcessRunner.run(
            executablePath: "/bin/echo",
            arguments: ["Async", "Test"],
            timeout: 5.0
        ) { result in
            switch result {
            case .success(let processResult):
                XCTAssertTrue(processResult.success)
                XCTAssertTrue(processResult.output.contains("Async Test"))
                expectation.fulfill()

            case .failure(let error):
                XCTFail("Unexpected error: \(error)")
            }
        }

        wait(for: [expectation], timeout: 10.0)
    }

    func testRunAsyncWithError() {
        let expectation = XCTestExpectation(description: "Async process fails")

        AsyncProcessRunner.run(
            executablePath: "/nonexistent/executable",
            arguments: [],
            timeout: 5.0
        ) { result in
            switch result {
            case .success:
                XCTFail("Expected failure, got success")

            case .failure(let error):
                if let processError = error as? AsyncProcessRunner.ProcessError,
                   case .executionFailed = processError {
                    expectation.fulfill()
                } else {
                    XCTFail("Expected executionFailed error, got \(error)")
                }
            }
        }

        wait(for: [expectation], timeout: 10.0)
    }

    func testRunAsyncTimeout() {
        let expectation = XCTestExpectation(description: "Async process times out")

        AsyncProcessRunner.run(
            executablePath: "/bin/sleep",
            arguments: ["10"],
            timeout: 0.5
        ) { result in
            switch result {
            case .success:
                XCTFail("Expected timeout, got success")

            case .failure(let error):
                if let processError = error as? AsyncProcessRunner.ProcessError,
                   case .timeout = processError {
                    expectation.fulfill()
                } else {
                    XCTFail("Expected timeout error, got \(error)")
                }
            }
        }

        wait(for: [expectation], timeout: 5.0)
    }

    func testMultipleAsyncProcesses() {
        let expectation1 = XCTestExpectation(description: "Process 1 completes")
        let expectation2 = XCTestExpectation(description: "Process 2 completes")
        let expectation3 = XCTestExpectation(description: "Process 3 completes")

        AsyncProcessRunner.run(executablePath: "/bin/echo", arguments: ["1"], timeout: 5.0) { result in
            if case .success = result { expectation1.fulfill() }
        }

        AsyncProcessRunner.run(executablePath: "/bin/echo", arguments: ["2"], timeout: 5.0) { result in
            if case .success = result { expectation2.fulfill() }
        }

        AsyncProcessRunner.run(executablePath: "/bin/echo", arguments: ["3"], timeout: 5.0) { result in
            if case .success = result { expectation3.fulfill() }
        }

        wait(for: [expectation1, expectation2, expectation3], timeout: 10.0)
    }

    func testAsyncProcessWithLargeOutput() {
        let expectation = XCTestExpectation(description: "Process with large output completes")

        // Generate large output
        let command = "for i in {1..1000}; do echo 'Line $i'; done"

        AsyncProcessRunner.run(
            executablePath: "/bin/sh",
            arguments: ["-c", command],
            timeout: 5.0
        ) { result in
            switch result {
            case .success(let processResult):
                XCTAssertTrue(processResult.success)
                XCTAssertFalse(processResult.output.isEmpty)
                // Verify we got substantial output
                XCTAssertGreaterThan(processResult.output.count, 1000)
                expectation.fulfill()

            case .failure(let error):
                XCTFail("Unexpected error: \(error)")
            }
        }

        wait(for: [expectation], timeout: 10.0)
    }

    // MARK: - Error Description Tests

    func testExecutionFailedErrorDescription() {
        let error = AsyncProcessRunner.ProcessError.executionFailed("Test error message")
        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("Test error message"))
    }

    func testTimeoutErrorDescription() {
        let error = AsyncProcessRunner.ProcessError.timeout(timeout: 5.0, output: "partial output")
        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("5"))
        XCTAssertTrue(error.errorDescription!.contains("timeout"))
    }

    // MARK: - Edge Cases

    func testEmptyArguments() throws {
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/echo",
            arguments: [],
            timeout: 5.0
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.exitCode, 0)
    }

    func testArgumentsWithSpaces() throws {
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/echo",
            arguments: ["Hello World", "With Spaces"],
            timeout: 5.0
        )

        XCTAssertTrue(result.success)
        XCTAssertTrue(result.output.contains("Hello World"))
        XCTAssertTrue(result.output.contains("With Spaces"))
    }

    func testArgumentsWithSpecialCharacters() throws {
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/echo",
            arguments: ["Test@#$%", "Special!Chars*"],
            timeout: 5.0
        )

        XCTAssertTrue(result.success)
        XCTAssertTrue(result.output.contains("Test@#$%"))
    }

    func testNoTimeout() throws {
        // Test with timeout of 0 (no timeout) - should use default
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/echo",
            arguments: ["test"],
            timeout: 0
        )

        XCTAssertTrue(result.success)
    }

    func testVeryShortTimeout() {
        // Even very fast commands should complete with reasonable timeout
        XCTAssertNoThrow(try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/echo",
            arguments: ["quick"],
            timeout: 1.0
        ))
    }

    // MARK: - Process Termination Reason Tests

    func testNormalTermination() throws {
        let result = try AsyncProcessRunner.runSynchronously(
            executablePath: "/bin/echo",
            arguments: ["test"],
            timeout: 5.0
        )

        XCTAssertEqual(result.terminationReason, .exit)
    }

    // MARK: - Concurrent Execution Tests

    func testConcurrentExecution() {
        let group = DispatchGroup()
        var results: [ProcessResult] = []
        let resultsLock = NSLock()

        for i in 0..<10 {
            group.enter()
            AsyncProcessRunner.run(
                executablePath: "/bin/echo",
                arguments: ["Concurrent \(i)"],
                timeout: 5.0
            ) { result in
                if case .success(let processResult) = result {
                    resultsLock.lock()
                    results.append(processResult)
                    resultsLock.unlock()
                }
                group.leave()
            }
        }

        let waitResult = group.wait(timeout: .now() + 15.0)
        XCTAssertEqual(waitResult, .success)
        XCTAssertEqual(results.count, 10)
        XCTAssertTrue(results.allSatisfy { $0.success })
    }
}

// MARK: - Async/Await Tests (macOS 12.0+)

@available(macOS 12.0, *)
final class AsyncAwaitProcessRunnerTests: XCTestCase {

    func testAsyncAwaitSuccess() async throws {
        let result = try await AsyncProcessRunner.run(
            executablePath: "/bin/echo",
            arguments: ["Async/Await Test"],
            timeout: 5.0
        )

        XCTAssertTrue(result.success)
        XCTAssertTrue(result.output.contains("Async/Await Test"))
    }

    func testAsyncAwaitFailure() async {
        do {
            _ = try await AsyncProcessRunner.run(
                executablePath: "/nonexistent/executable",
                arguments: [],
                timeout: 5.0
            )
            XCTFail("Expected error to be thrown")
        } catch {
            // Expected to throw
            XCTAssertTrue(error is AsyncProcessRunner.ProcessError)
        }
    }

    func testAsyncAwaitTimeout() async {
        do {
            _ = try await AsyncProcessRunner.run(
                executablePath: "/bin/sleep",
                arguments: ["10"],
                timeout: 0.5
            )
            XCTFail("Expected timeout error")
        } catch let error as AsyncProcessRunner.ProcessError {
            if case .timeout = error {
                // Expected
            } else {
                XCTFail("Expected timeout error, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testAsyncAwaitConcurrent() async throws {
        async let result1 = AsyncProcessRunner.run(executablePath: "/bin/echo", arguments: ["1"], timeout: 5.0)
        async let result2 = AsyncProcessRunner.run(executablePath: "/bin/echo", arguments: ["2"], timeout: 5.0)
        async let result3 = AsyncProcessRunner.run(executablePath: "/bin/echo", arguments: ["3"], timeout: 5.0)

        let (r1, r2, r3) = try await (result1, result2, result3)

        XCTAssertTrue(r1.success)
        XCTAssertTrue(r2.success)
        XCTAssertTrue(r3.success)
    }
}
