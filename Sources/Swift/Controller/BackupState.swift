import Foundation
import CoreData

struct PendingStudy {
    let objectID: NSManagedObjectID
    let studyUID: String
}

enum QueueDecision {
    case idle
    case finish
    case study(PendingStudy)
}

struct BackupState {
    var isBackupRunning = false
    var isBackupPaused = false
    var pendingStudies: [PendingStudy] = []
    var activeTransfers: Set<String> = []
    var retryCounts: [String: Int] = [:]
    var totalStudyCount: Int = 0
    var completedCount: Int = 0
    var hadTransferFailures = false
}

final class BackupStateManager {
    private let queue = DispatchQueue(label: "com.osirix.backup.state", attributes: .concurrent)
    private var state = BackupState()

    /// Execute a mutation against the managed `BackupState` on the manager's serial queue.
    /// - Parameter block: A closure that receives the current `BackupState` as an `inout` parameter and may modify it.
    /// - Returns: The value produced by `block`.
    @discardableResult
    func update<T>(_ block: (inout BackupState) -> T) -> T {
        queue.sync(flags: .barrier) {
            block(&state)
        }
    }

    /// Provides thread-safe read access to a snapshot of the current `BackupState`.
    /// - Parameters:
    ///   - block: A closure that receives a snapshot of the `BackupState` and produces a value.
    /// - Returns: The value produced by `block`.
    func read<T>(_ block: (BackupState) -> T) -> T {
        queue.sync {
            block(state)
        }
    }
}
