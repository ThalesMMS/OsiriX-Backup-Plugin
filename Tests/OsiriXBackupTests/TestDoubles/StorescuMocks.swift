import Foundation
@testable import OsiriXBackupPlugin

final class MockStorescuFileManager: FileManager {
    var existingPaths: Set<String> = []

    override func isExecutableFile(atPath path: String) -> Bool {
        existingPaths.contains(path)
    }
}

final class MockStorescuProcessRunner: StorescuProcessRunning {
    var validPaths: Set<String> = []
    var callCount = 0
    var lastPath: String?
    var lastArguments: [String]?

    func run(path: String, arguments: [String]) throws -> String {
        callCount += 1
        lastPath = path
        lastArguments = arguments

        guard validPaths.contains(path) else {
            throw StorescuProcessError.nonZeroExit(status: 1, reason: .exit, output: "")
        }
        return "storescu: DCMTK 3.6.7"
    }
}
