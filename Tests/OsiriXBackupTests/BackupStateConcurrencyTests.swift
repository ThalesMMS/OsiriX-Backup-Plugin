import CoreData
import Dispatch
@testable import OsiriXBackupPlugin
import XCTest

final class BackupStateTests: XCTestCase {

    // MARK: – BackupState default values

    func testBackupStateDefaultsAreCorrect() {
        let state = BackupState()

        XCTAssertFalse(state.isBackupRunning)
        XCTAssertFalse(state.isBackupPaused)
        XCTAssertTrue(state.pendingStudies.isEmpty)
        XCTAssertTrue(state.activeTransfers.isEmpty)
        XCTAssertTrue(state.retryCounts.isEmpty)
        XCTAssertEqual(state.totalStudyCount, 0)
        XCTAssertEqual(state.completedCount, 0)
        XCTAssertFalse(state.hadTransferFailures)
    }

    // MARK: – BackupStateManager read/update

    func testUpdateReturnsValueFromBlock() {
        let manager = BackupStateManager()
        let returned = manager.update { state -> Int in
            state.totalStudyCount = 7
            return 42
        }
        XCTAssertEqual(returned, 42)
    }

    func testReadReflectsLastUpdate() {
        let manager = BackupStateManager()
        manager.update { state in
            state.isBackupRunning = true
            state.totalStudyCount = 10
            state.completedCount = 5
        }
        let running = manager.read { $0.isBackupRunning }
        let total = manager.read { $0.totalStudyCount }
        let completed = manager.read { $0.completedCount }

        XCTAssertTrue(running)
        XCTAssertEqual(total, 10)
        XCTAssertEqual(completed, 5)
    }

    func testActiveTransfersCanBeUpdated() {
        let manager = BackupStateManager()
        manager.update { state in
            state.activeTransfers.insert("study-1")
            state.activeTransfers.insert("study-2")
        }
        let transfers = manager.read { $0.activeTransfers }
        XCTAssertEqual(transfers.count, 2)
        XCTAssertTrue(transfers.contains("study-1"))
    }

    func testRetryCountsCanBeIncremented() {
        let manager = BackupStateManager()
        manager.update { state in
            state.retryCounts["uid-abc"] = 1
        }
        manager.update { state in
            state.retryCounts["uid-abc", default: 0] += 1
        }
        let count = manager.read { $0.retryCounts["uid-abc"] }
        XCTAssertEqual(count, 2)
    }

    func testPendingStudiesCanBeModified() {
        let manager = BackupStateManager()
        let objectID = NSManagedObjectID()
        let pending = PendingStudy(objectID: objectID, studyUID: "test-uid")

        manager.update { state in
            state.pendingStudies.append(pending)
        }
        let studies = manager.read { $0.pendingStudies }
        XCTAssertEqual(studies.count, 1)
        XCTAssertEqual(studies.first?.studyUID, "test-uid")
    }
}

final class BackupStateConcurrencyTests: XCTestCase {
    func testConcurrentPauseResumeAndStopTogglesMaintainConsistency() {
        let manager = BackupStateManager()
        manager.update { state in
            state.isBackupRunning = true
            state.isBackupPaused = false
        }

        let iterations = 200
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "com.osirix.backup.concurrency-test", attributes: .concurrent)

        for index in 0..<iterations {
            group.enter()
            queue.async {
                manager.update { state in
                    if state.isBackupRunning {
                        state.isBackupPaused.toggle()
                        state.isBackupPaused.toggle()
                    }
                }
                group.leave()
            }

            group.enter()
            queue.async {
                if index.isMultiple(of: 5) {
                    manager.update { state in
                        state.isBackupRunning = false
                        state.isBackupPaused = false
                    }
                    manager.update { state in
                        state.isBackupRunning = true
                    }
                } else {
                    manager.update { state in
                        if state.isBackupRunning {
                            state.isBackupPaused.toggle()
                        }
                    }
                }
                group.leave()
            }
        }

        group.wait()
        let concurrentSnapshot = manager.read { ($0.isBackupRunning, $0.isBackupPaused) }
        XCTAssertTrue(concurrentSnapshot.0)
        XCTAssertFalse(!concurrentSnapshot.0 && concurrentSnapshot.1)

        manager.update { state in
            state.isBackupRunning = false
            state.isBackupPaused = false
        }

        let snapshot = manager.read { ($0.isBackupRunning, $0.isBackupPaused) }
        XCTAssertFalse(snapshot.0)
        XCTAssertFalse(snapshot.1)
    }

    func testConcurrentCounterUpdatesPreserveFinalCounts() {
        let manager = BackupStateManager()
        let iterations = 500
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "com.osirix.backup.counter-test", attributes: .concurrent)

        manager.update { state in
            state.totalStudyCount = iterations
            state.completedCount = 0
            state.hadTransferFailures = false
        }

        for index in 0..<iterations {
            group.enter()
            queue.async {
                manager.update { state in
                    state.completedCount += 1
                    if index.isMultiple(of: 17) {
                        state.hadTransferFailures = true
                    }
                }
                group.leave()
            }
        }

        group.wait()

        let snapshot = manager.read { $0 }
        XCTAssertEqual(snapshot.totalStudyCount, iterations)
        XCTAssertEqual(snapshot.completedCount, iterations)
        XCTAssertTrue(snapshot.hadTransferFailures)
    }
}
