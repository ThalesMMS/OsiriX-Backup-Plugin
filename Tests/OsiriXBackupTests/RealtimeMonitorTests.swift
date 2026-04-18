import XCTest
import Dispatch

final class RealtimeMonitorTests: XCTestCase {

    private var monitor: OsiriXRealtimeMonitor!

    override func setUp() {
        super.setUp()
        monitor = OsiriXRealtimeMonitor()
    }

    override func tearDown() {
        monitor.stopMonitoring()
        monitor = nil
        super.tearDown()
    }

    // MARK: - Initialization defaults

    func testInitialActiveTransfersIsEmpty() {
        XCTAssertEqual(monitor.recentActiveTransfers().count, 0)
    }

    func testInitialPerformanceMetricsIsEmpty() {
        XCTAssertEqual(monitor.recentPerformanceMetrics().count, 0)
    }

    func testDefaultUpdateIntervalIsOne() {
        XCTAssertEqual(monitor.updateInterval, 1.0, accuracy: 0.0001)
    }

    func testInitialRecentAlertsIsEmpty() {
        XCTAssertTrue(monitor.recentAlerts().count == 0)
    }

    // MARK: - updateInterval validation

    func testUpdateIntervalRejectedIfZeroOrNegative() {
        monitor.updateInterval = 2.0
        monitor.updateInterval = 0
        XCTAssertEqual(monitor.updateInterval, 2.0, accuracy: 0.001, "Setting interval to 0 should retain previous value")

        monitor.updateInterval = -1
        XCTAssertEqual(monitor.updateInterval, 2.0, accuracy: 0.001, "Setting interval to negative should retain previous value")
    }

    func testUpdateIntervalAcceptsPositiveValues() {
        monitor.updateInterval = 5.0
        XCTAssertEqual(monitor.updateInterval, 5.0, accuracy: 0.001)
    }

    // MARK: - trackTransfer

    func testTrackTransferAddsItemToActiveTransfers() {
        let item = makeTransferItem(studyUID: "uid-1")
        monitor.trackTransfer(item)
        flushMonitorWrites()

        XCTAssertNotNil(monitor.recentActiveTransfers()["uid-1"])
    }

    func testTrackMultipleTransfersStoredByUID() {
        let item1 = makeTransferItem(studyUID: "uid-A")
        let item2 = makeTransferItem(studyUID: "uid-B")
        monitor.trackTransfer(item1)
        monitor.trackTransfer(item2)
        flushMonitorWrites()

        let transfers = monitor.recentActiveTransfers()
        XCTAssertNotNil(transfers["uid-A"])
        XCTAssertNotNil(transfers["uid-B"])
    }

    func testUpdateTransferProgressClampsOutOfRangeValues() {
        let item = makeTransferItem(studyUID: "uid-clamp")
        monitor.trackTransfer(item)
        flushMonitorWrites()

        monitor.updateTransferProgress("uid-clamp", progress: 150, speed: 3.5)
        flushMonitorWrites()

        let transfer = monitor.recentActiveTransfers()["uid-clamp"] as? NSDictionary
        XCTAssertEqual((transfer?["transferredImages"] as? NSNumber)?.uintValue, 100)
        XCTAssertEqual(transfer?["transferSpeed"] as? Double ?? 0, 3.5, accuracy: 0.0001)
    }

    func testFlushPendingWritesCompletionCanReadSnapshots() {
        let item = makeTransferItem(studyUID: "uid-flush")
        monitor.trackTransfer(item)

        let expectation = expectation(description: "Flush completion reads snapshot")
        monitor.flushPendingWrites {
            XCTAssertNotNil(self.monitor.recentActiveTransfers()["uid-flush"])
            expectation.fulfill()
        }

        wait(for: [expectation], timeout: 1.0)
    }

    // MARK: - currentSystemStatus

    func testCurrentSystemStatusContainsExpectedKeys() {
        let status = monitor.currentSystemStatus()

        XCTAssertNotNil(status["activeTransfers"])
        XCTAssertNotNil(status["totalSpeed"])
        XCTAssertNotNil(status["averageProgress"])
        XCTAssertNotNil(status["currentSpeed"])
        if let cpuUsage = status["cpuUsage"] {
            XCTAssertTrue(cpuUsage is Double || cpuUsage is NSNumber)
        }
        XCTAssertNotNil(status["memoryUsage"])
        XCTAssertNotNil(status["diskSpace"])
    }

    func testCurrentSystemStatusReturnsZeroActiveTransfersWhenEmpty() {
        let status = monitor.currentSystemStatus()
        XCTAssertEqual(status["activeTransfers"] as? Int, 0)
    }

    func testCurrentSystemStatusCountsOnlyInProgressTransfers() {
        let inProgress = makeTransferItem(studyUID: "active")
        inProgress.status = .inProgress
        let pending = makeTransferItem(studyUID: "pending")
        pending.status = .pending

        monitor.trackTransfer(inProgress)
        monitor.trackTransfer(pending)
        flushMonitorWrites()

        let status = monitor.currentSystemStatus()
        XCTAssertEqual(status["activeTransfers"] as? Int, 1)
    }

    func testAverageProgressIsZeroWithNoActiveTransfers() {
        let status = monitor.currentSystemStatus()
        XCTAssertEqual(status["averageProgress"] as? Double ?? -1, 0.0, accuracy: 0.0001)
    }

    // MARK: - recentAlerts

    func testRecentAlertsReturnsEmptyInitially() {
        XCTAssertEqual(monitor.recentAlerts().count, 0)
    }

    // MARK: - generatePerformanceReport (no-crash)

    func testGeneratePerformanceReportWithNoMetricsDoesNotCrash() {
        // Should log a "no metrics" message and return without crashing
        monitor.generatePerformanceReport()
    }

    // MARK: - exportMetrics

    func testExportMetricsCreatesHeaderOnlyFileWhenNoMetrics() throws {
        let tempPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("monitor_export_\(UUID().uuidString).csv").path

        monitor.exportMetrics(to: tempPath)
        defer { try? FileManager.default.removeItem(atPath: tempPath) }

        let content = try String(contentsOfFile: tempPath, encoding: .utf8)
        XCTAssertTrue(content.hasPrefix("Timestamp,Active Transfers,Speed"), "CSV should start with header")
    }

    func testExportMetricsHeaderIsCorrect() throws {
        let tempPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("monitor_header_\(UUID().uuidString).csv").path
        defer { try? FileManager.default.removeItem(atPath: tempPath) }

        monitor.exportMetrics(to: tempPath)

        let content = try String(contentsOfFile: tempPath, encoding: .utf8)
        XCTAssertTrue(content.contains("Timestamp"))
        XCTAssertTrue(content.contains("Active Transfers"))
        XCTAssertTrue(content.contains("Speed"))
        XCTAssertTrue(content.contains("CPU"))
        XCTAssertTrue(content.contains("Memory"))
        XCTAssertTrue(content.contains("Disk"))
    }

    // MARK: - statusUpdateHandler

    func testStatusUpdateHandlerIsCalledFromUpdateCycle() {
        let handlerCalled = expectation(description: "statusUpdateHandler called")
        handlerCalled.assertForOverFulfill = false
        monitor.statusUpdateHandler = { [weak self] _ in
            XCTAssertGreaterThan(self?.monitor.recentPerformanceMetrics().count ?? 0, 0)
            handlerCalled.fulfill()
        }

        // Manually trigger an update cycle instead of relying on the timer
        // We do this by calling startMonitoring and waiting a short interval
        monitor.updateInterval = 0.2
        monitor.startMonitoring()
        defer { monitor.stopMonitoring() }

        wait(for: [handlerCalled], timeout: 2.0)
    }

    // MARK: - alertHandler

    func testAlertHandlerCanBeInvoked() {
        let expectation = expectation(description: "alert handler invoked")
        monitor.alertHandler = { alert in
            XCTAssertEqual(alert, "test alert")
            expectation.fulfill()
        }

        monitor.alertHandler?("test alert")

        wait(for: [expectation], timeout: 1.0)
    }

    // MARK: - Concurrency safety

    func testConcurrentTrackTransferDoesNotCrash() {
        let group = DispatchGroup()
        let concurrentQueue = DispatchQueue(label: "test.concurrent", attributes: .concurrent)

        for i in 0..<50 {
            group.enter()
            concurrentQueue.async {
                let item = self.makeTransferItem(studyUID: "concurrent-\(i)")
                self.monitor.trackTransfer(item)
                group.leave()
            }
        }

        let result = group.wait(timeout: .now() + 5.0)
        XCTAssertNotEqual(result, .timedOut)
    }

    func testConcurrentStatusReadsDoNotCrash() {
        let group = DispatchGroup()
        let concurrentQueue = DispatchQueue(label: "test.read.concurrent", attributes: .concurrent)

        for _ in 0..<50 {
            group.enter()
            concurrentQueue.async {
                _ = self.monitor.currentSystemStatus()
                group.leave()
            }
        }

        let result = group.wait(timeout: .now() + 5.0)
        XCTAssertNotEqual(result, .timedOut)
    }

    // MARK: - Helpers

    private func makeTransferItem(studyUID: String) -> OsiriXTransferQueueItem {
        let item = OsiriXTransferQueueItem()
        item.studyUID = studyUID
        item.status = .inProgress
        item.totalImages = 100
        item.transferredImages = 0
        item.transferSpeed = 0.0
        return item
    }

    private func flushMonitorWrites() {
        let expectation = expectation(description: "Monitor writes flushed")
        monitor.flushPendingWrites {
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 1.0)
    }
}
