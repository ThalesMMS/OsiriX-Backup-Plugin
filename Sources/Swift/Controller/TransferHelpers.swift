import Foundation

enum TransferHelpers {
    /// Locate the bundled "findscu" executable and return its filesystem path.
    /// - Parameter bundle: The bundle to search for the executable.
    /// - Returns: The filesystem path to the bundled `findscu` executable if found and executable, `nil` otherwise.
    static func bundledFindscuPath(in bundle: Bundle) -> String? {
        bundledExecutablePath(named: "findscu", in: bundle)
    }

    /// Locate the bundled executable "storescu" and return its filesystem path if present and executable.
    /// - Returns: The filesystem path to the "storescu" executable if found and executable, `nil` otherwise.
    static func bundledStorescuPath(in bundle: Bundle) -> String? {
        bundledExecutablePath(named: "storescu", in: bundle)
    }

    /// Locates an executable with the specified name inside the given bundle, checking both the bundle resources and a `Contents/Resources` fallback.
    /// - Returns: The filesystem path to the executable if it exists and is executable, `nil` otherwise.
    private static func bundledExecutablePath(named executableName: String, in bundle: Bundle) -> String? {
        let resourcePath = bundle.path(forResource: executableName, ofType: nil)
        if let resourcePath, FileManager.default.isExecutableFile(atPath: resourcePath) {
            return resourcePath
        }

        let candidate = (bundle.bundlePath as NSString).appendingPathComponent("Contents/Resources/\(executableName)")
        if FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }

        return nil
    }
}

struct RemoteStudyChecker {
    typealias SyncRunner = (String, [String], TimeInterval) throws -> ProcessResult
    typealias AsyncRunner = (String, [String], TimeInterval, @escaping (Result<ProcessResult, Error>) -> Void) -> Void

    private let hostAddress: String
    private let portNumber: Int
    private let aeTitle: String
    private let aeDestination: String
    private let findscuResolver: () -> String?
    private let failureAlertHandler: (Int32, Process.TerminationReason, String) -> Void
    private let syncRunner: SyncRunner
    private let asyncRunner: AsyncRunner

    init(
        hostAddress: String,
        portNumber: Int,
        aeTitle: String,
        aeDestination: String,
        findscuResolver: @escaping () -> String?,
        failureAlertHandler: @escaping (Int32, Process.TerminationReason, String) -> Void,
        syncRunner: @escaping SyncRunner = { executablePath, arguments, timeout in
            try AsyncProcessRunner.runSynchronously(
                executablePath: executablePath,
                arguments: arguments,
                timeout: timeout
            )
        },
        asyncRunner: @escaping AsyncRunner = { executablePath, arguments, timeout, completion in
            AsyncProcessRunner.run(
                executablePath: executablePath,
                arguments: arguments,
                timeout: timeout,
                completion: completion
            )
        }
    ) {
        self.hostAddress = hostAddress
        self.portNumber = portNumber
        self.aeTitle = aeTitle
        self.aeDestination = aeDestination
        self.findscuResolver = findscuResolver
        self.failureAlertHandler = failureAlertHandler
        self.syncRunner = syncRunner
        self.asyncRunner = asyncRunner
    }

    /// Checks whether a remote DICOM study with the given StudyInstanceUID exists on the configured destination.
    ///
    /// Resolves the `findscu` executable via the configured resolver, runs a STUDY-level query for `studyUID`, and inspects response markers in the command output.
    /// - Returns: `true` if `findscu` reports one or more response datasets; `false` otherwise. Verification failures are routed through `failureAlertHandler`.
    /// - Note: If the command exits with a non-success status, the configured `failureAlertHandler` is invoked with the command's exit code, termination reason, and combined output.
    func studyExistsOnDestination(studyUID: String) -> Bool {
        guard let findscuPath = findscuResolver() else {
            reportVerificationFailure(studyUID: studyUID, message: "findscu executable could not be resolved.")
            return false
        }

        do {
            let result = try syncRunner(findscuPath, verboseQueryArguments(for: studyUID), 30.0)

            guard result.success else {
                NSLog(
                    "[OsiriXBackupController] findscu falhou ao verificar estudo %@: status=%d reason=%@ output=%@",
                    studyUID,
                    result.exitCode,
                    String(describing: result.terminationReason),
                    result.combinedOutput
                )
                failureAlertHandler(result.exitCode, result.terminationReason, result.combinedOutput)
                return false
            }

            return extractFindSCUMatchCount(from: result.output) > 0
        } catch {
            NSLog("[OsiriXBackupController] Erro ao executar findscu: %@", error.localizedDescription)
            reportVerificationFailure(studyUID: studyUID, message: "findscu execution failed: \(error.localizedDescription)")
            return false
        }
    }

    /// Checks whether a remote DICOM study with the given Study Instance UID exists on the configured destination and invokes the completion with the result.
    /// - Parameters:
    ///   - studyUID: The Study Instance UID to query on the destination AE.
    ///   - completion: Called with `true` if the study is found, `false` otherwise. The completion is always invoked exactly once.
    func studyExistsOnDestinationAsync(
        studyUID: String,
        completion: @escaping (Bool) -> Void
    ) {
        guard let findscuPath = findscuResolver() else {
            reportVerificationFailure(studyUID: studyUID, message: "findscu executable could not be resolved.")
            completion(false)
            return
        }

        asyncRunner(findscuPath, verboseQueryArguments(for: studyUID), 30.0) { result in
            switch result {
            case .success(let processResult):
                if processResult.success {
                    completion(extractFindSCUMatchCount(from: processResult.output) > 0)
                } else {
                    NSLog(
                        "[OsiriXBackupController] findscu falhou ao verificar estudo %@: status=%d",
                        studyUID,
                        processResult.exitCode
                    )
                    failureAlertHandler(
                        processResult.exitCode,
                        processResult.terminationReason,
                        "findscu failed while verifying study \(studyUID): \(processResult.combinedOutput)"
                    )
                    completion(false)
                }
            case .failure(let error):
                NSLog("[OsiriXBackupController] Erro ao executar findscu: %@", error.localizedDescription)
                reportVerificationFailure(studyUID: studyUID, message: "findscu execution failed: \(error.localizedDescription)")
                completion(false)
            }
        }
    }

    /// Checks whether a study with the given Study Instance UID exists on the configured destination by running `findscu` in a simplified count/check mode.
    /// On a non-zero/failed process result the configured `failureAlertHandler` is invoked with the process exit information.
    /// - Parameters:
    ///   - studyUID: The Study Instance UID to look up on the remote AE.
    /// - Returns: `true` if the `findscu` output reports one or more response datasets, `false` otherwise.
    func studyExistsWithCountCheck(studyUID: String) -> Bool {
        guard let findscuPath = findscuResolver() else {
            reportVerificationFailure(studyUID: studyUID, message: "findscu executable could not be resolved.")
            return false
        }

        do {
            let result = try syncRunner(findscuPath, countCheckArguments(for: studyUID), 35.0)

            guard result.success else {
                NSLog(
                    "[OsiriXBackupController] findscu falhou em verificação simplificada para %@: status=%d",
                    studyUID,
                    result.exitCode
                )
                failureAlertHandler(result.exitCode, result.terminationReason, result.combinedOutput)
                return false
            }

            return extractFindSCUMatchCount(from: result.output) > 0
        } catch {
            NSLog("[OsiriXBackupController] Erro ao executar findscu em modo simplificado: %@", error.localizedDescription)
            reportVerificationFailure(studyUID: studyUID, message: "findscu count-check execution failed: \(error.localizedDescription)")
            return false
        }
    }

    /// Checks whether a remote study exists by running a simplified count-style `findscu` query and reporting the result via the completion handler.
    /// - Parameters:
    ///   - studyUID: The Study Instance UID to query on the remote destination.
    ///   - completion: Called with `true` if the `findscu` invocation succeeds and its output contains the marker "# Dicom-Data-Set", `false` otherwise. If the `findscu` executable cannot be resolved the completion is called with `false`.
    func studyExistsWithCountCheckAsync(
        studyUID: String,
        completion: @escaping (Bool) -> Void
    ) {
        guard let findscuPath = findscuResolver() else {
            reportVerificationFailure(studyUID: studyUID, message: "findscu executable could not be resolved.")
            completion(false)
            return
        }

        asyncRunner(findscuPath, countCheckArguments(for: studyUID), 35.0) { result in
            switch result {
            case .success(let processResult):
                if processResult.success {
                    completion(extractFindSCUMatchCount(from: processResult.output) > 0)
                } else {
                    failureAlertHandler(
                        processResult.exitCode,
                        processResult.terminationReason,
                        "findscu count-check failed while verifying study \(studyUID): \(processResult.combinedOutput)"
                    )
                    completion(false)
                }
            case .failure(let error):
                NSLog("[OsiriXBackupController] Erro ao executar findscu: %@", error.localizedDescription)
                reportVerificationFailure(studyUID: studyUID, message: "findscu count-check execution failed: \(error.localizedDescription)")
                completion(false)
            }
        }
    }

    private func verboseQueryArguments(for studyUID: String) -> [String] {
        [
            "-v",
            "-aet", aeTitle,
            "-aec", aeDestination,
            "-P",
            "-k", "QueryRetrieveLevel=STUDY",
            "-k", "StudyInstanceUID=\(studyUID)",
            hostAddress,
            "\(portNumber)"
        ]
    }

    private func countCheckArguments(for studyUID: String) -> [String] {
        [
            "-S", "-xi",
            "-k", "0008,0052=STUDY",
            "-k", "0020,000D=\(studyUID)",
            "-k", "0020,1200",
            "-k", "0020,1206",
            "-aet", aeTitle,
            "-aec", aeDestination,
            "-to", "30",
            hostAddress,
            "\(portNumber)"
        ]
    }

    private func reportVerificationFailure(studyUID: String, message: String) {
        failureAlertHandler(-1, .exit, "Study \(studyUID): \(message)")
    }

    private func extractFindSCUMatchCount(from output: String) -> Int {
        if let receivedMatches = firstIntegerMatch(in: output, pattern: #"(?i)received\s+(\d+)\s+matches"#) {
            return receivedMatches
        }

        if let responseMatches = firstIntegerMatch(in: output, pattern: #"(?i)(\d+)\s+(?:matches|responses)\s+received"#) {
            return responseMatches
        }

        let datasetCount = output
            .components(separatedBy: .newlines)
            .filter { line in
                let lowercased = line.lowercased()
                return lowercased.contains("# dicom-data-set")
            }
            .count
        if datasetCount > 0 {
            return datasetCount
        }

        let responseCount = output
            .components(separatedBy: .newlines)
            .filter { line in
                let lowercased = line.lowercased()
                return lowercased.contains("c-find-rsp") && !lowercased.contains("data set: none")
            }
            .count
        return responseCount
    }

    private func firstIntegerMatch(in output: String, pattern: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(output.startIndex..<output.endIndex, in: output)
        guard let match = regex.firstMatch(in: output, range: range),
              match.numberOfRanges > 1,
              let valueRange = Range(match.range(at: 1), in: output) else { return nil }
        return Int(output[valueRange])
    }
}
