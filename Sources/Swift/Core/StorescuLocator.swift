import Foundation

/// Errors that can occur during storescu process execution
public enum StorescuProcessError: LocalizedError {
    case nonZeroExit(status: Int32, reason: Process.TerminationReason, output: String)
    case executionFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .nonZeroExit(status, reason, output):
            let reasonDescription: String
            switch reason {
            case .exit:
                reasonDescription = "exit"
            case .uncaughtSignal:
                reasonDescription = "signal"
            @unknown default:
                reasonDescription = "unknown"
            }
            if output.isEmpty {
                return "storescu terminou com código \(status) (motivo: \(reasonDescription))"
            } else {
                return "storescu terminou com código \(status) (motivo: \(reasonDescription)). Saída: \(output)"
            }
        case .executionFailed(let message):
            return "Falha ao executar storescu: \(message)"
        }
    }
}

/// Protocol for running storescu processes
public protocol StorescuProcessRunning {
    func run(path: String, arguments: [String]) throws -> String
}

/// Default implementation of storescu process runner
public struct DefaultStorescuProcessRunner: StorescuProcessRunning {
    public init() {}

    /// Execute the executable at the given filesystem path with the provided arguments and return the combined standard output and standard error.
    /// - Parameters:
    ///   - path: Filesystem path to the executable to run.
    ///   - arguments: Arguments to pass to the executable.
    /// - Returns: The combined contents of the process's stdout and stderr.
    /// - Throws: `StorescuProcessError.executionFailed` if the process could not be started.
    ///           `StorescuProcessError.nonZeroExit` if the process terminates with a non-zero exit status; the error includes the exit status, termination reason, and captured output.
    public func run(path: String, arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let outputQueue = DispatchQueue(label: "com.osirix.backup.storescu.output")
        var outputData = Data()
        let readHandle = pipe.fileHandleForReading

        readHandle.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            outputQueue.sync {
                outputData.append(data)
            }
        }

        do {
            try process.run()
        } catch {
            readHandle.readabilityHandler = nil
            throw StorescuProcessError.executionFailed(error.localizedDescription)
        }

        process.waitUntilExit()

        readHandle.readabilityHandler = nil
        let remainingData = readHandle.readDataToEndOfFile()
        outputQueue.sync {
            outputData.append(remainingData)
        }
        try? readHandle.close()

        let data = outputQueue.sync { outputData }
        let output = String(data: data, encoding: .utf8) ?? ""

        if process.terminationStatus != 0 {
            throw StorescuProcessError.nonZeroExit(
                status: process.terminationStatus,
                reason: process.terminationReason,
                output: output
            )
        }

        return output
    }
}

/// Locates and validates storescu executable from DCMTK
public struct StorescuLocator {
    public struct Environment {
        public let fileManager: FileManager
        public let processRunner: StorescuProcessRunning
        public let candidatePaths: [String]
        public let cachedPathProvider: () -> String?
        public let updateCachedPath: (String?) -> Void
        public let bundledExecutablePath: () -> String?

        public init(
            fileManager: FileManager,
            processRunner: StorescuProcessRunning,
            candidatePaths: [String],
            cachedPathProvider: @escaping () -> String?,
            updateCachedPath: @escaping (String?) -> Void,
            bundledExecutablePath: @escaping () -> String?
        ) {
            self.fileManager = fileManager
            self.processRunner = processRunner
            self.candidatePaths = candidatePaths
            self.cachedPathProvider = cachedPathProvider
            self.updateCachedPath = updateCachedPath
            self.bundledExecutablePath = bundledExecutablePath
        }
    }

    private let environment: Environment

    public init(environment: Environment) {
        self.environment = environment
    }

    /// Resolves the path to a valid storescu executable
    /// Locate a valid `storescu` executable by checking the cached path, a bundled fallback, and the configured candidate paths.
    /// 
    /// If a valid executable is found the cached path is updated to that path; if none is found the cache is cleared.
    /// - Returns: The resolved executable path, or `nil` if no valid executable was found.
    public func resolve() -> String? {
        // Check cached path first
        if let cached = environment.cachedPathProvider(),
           environment.fileManager.isExecutableFile(atPath: cached),
           testExecutable(at: cached) {
            return cached
        }

        // Build lookup paths
        var lookupPaths = environment.candidatePaths
        if let bundled = environment.bundledExecutablePath(), !lookupPaths.contains(bundled) {
            lookupPaths.insert(bundled, at: 0)
        }

        // Search for valid executable
        for path in lookupPaths {
            guard environment.fileManager.isExecutableFile(atPath: path) else { continue }
            if testExecutable(at: path) {
                environment.updateCachedPath(path)
                return path
            }
        }

        // Not found
        environment.updateCachedPath(nil)
        return nil
    }

    /// Tests if the executable at the given path is a valid storescu
    /// - Parameter path: Path to test
    /// Validates that the executable at the given filesystem path is the DCMTK `storescu` binary.
    /// - Parameter path: Filesystem path to the candidate executable.
    /// - Returns: `true` if running the executable with `--version` produces output containing both `"storescu"` and `"DCMTK"`, `false` otherwise (including when execution fails).
    public func testExecutable(at path: String) -> Bool {
        do {
            let output = try environment.processRunner.run(path: path, arguments: ["--version"])
            return output.contains("storescu") && output.contains("DCMTK")
        } catch {
            NSLog("[StorescuLocator] Failed to validate storescu at %@: %@", path, error.localizedDescription)
            return false
        }
    }
}
