import Foundation

/// Result of an asynchronous process execution
public struct ProcessResult {
    public let exitCode: Int32
    public let terminationReason: Process.TerminationReason
    public let output: String
    public let error: String

    public init(exitCode: Int32, terminationReason: Process.TerminationReason, output: String, error: String) {
        self.exitCode = exitCode
        self.terminationReason = terminationReason
        self.output = output
        self.error = error
    }

    public var success: Bool {
        exitCode == 0
    }

    public var combinedOutput: String {
        if error.isEmpty {
            return output
        } else if output.isEmpty {
            return error
        } else {
            return output + "\n" + error
        }
    }
}

/// Runs external processes asynchronously without blocking the calling thread
public final class AsyncProcessRunner {

    /// Runs a process asynchronously and calls the completion handler when done
    /// - Parameters:
    ///   - executablePath: Path to the executable
    ///   - arguments: Command line arguments
    ///   - timeout: Optional timeout in seconds (default: 30)
    ///   - completion: Completion handler called with the result
    public static func run(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval = 30.0,
        completion: @escaping (Result<ProcessResult, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let result = try runSynchronously(
                    executablePath: executablePath,
                    arguments: arguments,
                    timeout: timeout
                )
                completion(.success(result))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Runs a process synchronously with timeout support
    /// - Parameters:
    ///   - executablePath: Path to the executable
    ///   - arguments: Command line arguments
    ///   - timeout: Optional timeout in seconds
    /// - Returns: ProcessResult
    /// - Throws: ProcessError if execution fails
    public static func runSynchronously(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval = 30.0
    ) throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        var didTimeout = false
        var timeoutTimer: Timer?

        // Setup timeout
        if timeout > 0 {
            timeoutTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { _ in
                if process.isRunning {
                    didTimeout = true
                    process.terminate()
                    NSLog("[AsyncProcessRunner] Process timed out after %.1f seconds: %@", timeout, executablePath)
                }
            }
        }

        // Run process
        do {
            try process.run()
        } catch {
            timeoutTimer?.invalidate()
            throw ProcessError.executionFailed("Failed to start process: \(error.localizedDescription)")
        }

        // Wait for completion
        process.waitUntilExit()
        timeoutTimer?.invalidate()

        // Read output
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()

        let output = String(data: outputData, encoding: .utf8) ?? ""
        let error = String(data: errorData, encoding: .utf8) ?? ""

        if didTimeout {
            throw ProcessError.timeout(timeout: timeout, output: output)
        }

        let result = ProcessResult(
            exitCode: process.terminationStatus,
            terminationReason: process.terminationReason,
            output: output,
            error: error
        )

        return result
    }

    /// Errors that can occur during process execution
    public enum ProcessError: LocalizedError {
        case executionFailed(String)
        case timeout(timeout: TimeInterval, output: String)

        public var errorDescription: String? {
            switch self {
            case .executionFailed(let message):
                return "Process execution failed: \(message)"
            case .timeout(let timeout, _):
                return "Process timeout after \(timeout) seconds"
            }
        }
    }
}

/// Async/await version for modern Swift
@available(macOS 12.0, *)
extension AsyncProcessRunner {
    /// Runs a process asynchronously using async/await
    /// - Parameters:
    ///   - executablePath: Path to the executable
    ///   - arguments: Command line arguments
    ///   - timeout: Optional timeout in seconds
    /// - Returns: ProcessResult
    public static func run(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval = 30.0
    ) async throws -> ProcessResult {
        return try await withCheckedThrowingContinuation { continuation in
            run(executablePath: executablePath, arguments: arguments, timeout: timeout) { result in
                continuation.resume(with: result)
            }
        }
    }
}
