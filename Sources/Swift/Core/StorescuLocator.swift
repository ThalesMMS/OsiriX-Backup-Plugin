import Foundation

/// Errors that can occur during storescu process execution
enum StorescuProcessError: LocalizedError {
    case nonZeroExit(status: Int32, reason: Process.TerminationReason, output: String)
    case executionFailed(String)

    var errorDescription: String? {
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
protocol StorescuProcessRunning {
    func run(path: String, arguments: [String]) throws -> String
}

/// Default implementation of storescu process runner
struct DefaultStorescuProcessRunner: StorescuProcessRunning {
    func run(path: String, arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
        } catch {
            throw StorescuProcessError.executionFailed(error.localizedDescription)
        }

        process.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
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
struct StorescuLocator {
    struct Environment {
        let fileManager: FileManager
        let processRunner: StorescuProcessRunning
        let candidatePaths: [String]
        let cachedPathProvider: () -> String?
        let updateCachedPath: (String?) -> Void
        let bundledExecutablePath: () -> String?
    }

    private let environment: Environment

    init(environment: Environment) {
        self.environment = environment
    }

    /// Resolves the path to a valid storescu executable
    /// - Returns: Path to storescu if found and valid, nil otherwise
    func resolve() -> String? {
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
    /// - Returns: true if valid storescu, false otherwise
    func testExecutable(at path: String) -> Bool {
        do {
            let output = try environment.processRunner.run(path: path, arguments: ["--version"])
            return output.contains("storescu") && output.contains("DCMTK")
        } catch {
            NSLog("[StorescuLocator] Falha ao validar storescu em %@: %@", path, error.localizedDescription)
            return false
        }
    }
}
