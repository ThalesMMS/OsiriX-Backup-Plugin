import Foundation

@objcMembers
public final class OsiriXRealtimeMonitor: NSObject {
    private struct TransferSnapshot {
        let studyUID: String
        let status: OsiriXTransferStatus
        let transferSpeed: Double
        let progress: Double
        let totalImages: UInt
        let transferredImages: UInt
    }

    public var updateInterval: TimeInterval {
        didSet {
            if updateInterval <= 0 { updateInterval = oldValue }
            if monitorTimer != nil { restartTimer() }
        }
    }
    public var statusUpdateHandler: ((NSDictionary) -> Void)?
    public var alertHandler: ((String) -> Void)?

    private let synchronizationQueue = DispatchQueue(label: "com.osirix.backup.monitor", attributes: .concurrent)
    private var _activeTransfers: [String: TransferSnapshot]
    private var _performanceMetrics: NSMutableArray
    private var alertHistory: NSMutableArray
    private var monitorTimer: Timer?
    private var lastAverageProgress: Double = 0
    private var consecutiveUnchangedCount = 0
    private let stalledProgressThreshold = 3

    public override init() {
        self._activeTransfers = [:]
        self._performanceMetrics = NSMutableArray()
        self.alertHistory = NSMutableArray()
        self.updateInterval = 1.0
        super.init()
    }

    deinit {
        stopMonitoring()
    }

    /// Begins periodic monitoring using the current `updateInterval`.
    /// - Details: Stops any existing monitoring, then schedules a repeating timer on the main run loop that invokes periodic status collection and alert checks at each interval.
    public func startMonitoring() {
        stopMonitoring()
        monitorTimer = Timer(timeInterval: updateInterval, repeats: true) { [weak self] _ in
            self?.updateMonitoringStatus()
        }
        RunLoop.main.add(monitorTimer!, forMode: .common)
        NSLog("[RealtimeMonitor] Started monitoring with %.1fs interval", updateInterval)
    }

    /// Stops periodic monitoring and invalidates the internal timer.
    /// After calling this, scheduled status sampling and any further handler invocations are cancelled and the monitor's timer is released.
    public func stopMonitoring() {
        monitorTimer?.invalidate()
        monitorTimer = nil
        NSLog("[RealtimeMonitor] Stopped monitoring")
    }

    /// Registers a transfer for monitoring using its study identifier as the lookup key.
    /// - Parameters:
    ///   - item: The transfer queue item to track; its `studyUID` will be used as the dictionary key.
    public func trackTransfer(_ item: OsiriXTransferQueueItem) {
        let snapshot = TransferSnapshot(
            studyUID: item.studyUID,
            status: item.status,
            transferSpeed: item.transferSpeed,
            progress: item.progressPercentage(),
            totalImages: item.totalImages,
            transferredImages: item.transferredImages
        )
        synchronizationQueue.async(flags: .barrier) {
            self._activeTransfers[snapshot.studyUID] = snapshot
        }
    }

    /// Updates the tracked transfer's progress and reported transfer speed.
    /// - Parameters:
    ///   - studyUID: The identifier of the study whose transfer should be updated.
    ///   - progress: Completion percentage for the transfer (0...100).
    ///   - speed: Current transfer speed in megabytes per second.
    public func updateTransferProgress(_ studyUID: String, progress: Double, speed: Double) {
        synchronizationQueue.async(flags: .barrier) {
            guard progress.isFinite,
                  let item = self._activeTransfers[studyUID] else { return }
            let clampedProgress = min(max(progress, 0), 100)
            let transferred = UInt(Double(item.totalImages) * clampedProgress / 100.0)
            self._activeTransfers[studyUID] = TransferSnapshot(
                studyUID: item.studyUID,
                status: item.status,
                transferSpeed: speed,
                progress: clampedProgress,
                totalImages: item.totalImages,
                transferredImages: min(transferred, item.totalImages)
            )
        }
    }

    /// Runs `completion` after all queued monitor mutations submitted before this call have finished.
    /// This is useful for tests and callers that need a deterministic snapshot after asynchronous updates.
    @nonobjc public func flushPendingWrites(completion: @escaping () -> Void) {
        synchronizationQueue.async(flags: .barrier) {
            DispatchQueue.global().async {
                completion()
            }
        }
    }

    /// Assembles a snapshot of current transfer activity and basic system metrics.
    /// 
    /// The returned dictionary contains the following keys:
    /// - "activeTransfers": `Int` — number of transfers with status `.inProgress`.
    /// - "totalSpeed": `Double` — aggregated transfer speed (MB/s).
    /// - "averageProgress": `Double` — mean per-transfer progress as a percentage (0–100).
    /// - "currentSpeed": `Double` — same value as `totalSpeed`.
    /// - "cpuUsage": `Double` — CPU usage as a percentage (0–100), present only when real sampling is available.
    /// - "memoryUsage": `Double` — estimated memory usage as a percentage (0–100).
    /// - "diskSpace": `Double` — available disk space in bytes.
    /// - Returns: An `NSDictionary` mapping the keys above to their current values.
    public func currentSystemStatus() -> NSDictionary {
        var status: [String: Any] = [:]
        let transfers = synchronizationQueue.sync {
            Array(_activeTransfers.values)
        }

        var activeCount = 0
        var totalSpeed = 0.0
        var totalProgress = 0.0

        for item in transfers where item.status == .inProgress {
            activeCount += 1
            totalSpeed += item.transferSpeed
            totalProgress += item.progress
        }

        status["activeTransfers"] = activeCount
        status["totalSpeed"] = totalSpeed
        status["averageProgress"] = activeCount > 0 ? totalProgress / Double(activeCount) : 0.0
        status["currentSpeed"] = totalSpeed
        if let cpuUsage = cpuUsage() {
            status["cpuUsage"] = cpuUsage
        }
        status["memoryUsage"] = memoryUsage()
        status["diskSpace"] = availableDiskSpace()

        return status as NSDictionary
    }

    /// Returns a snapshot copy of the recorded alerts.
    /// - Returns: An `NSArray` of alert entries where each entry is an `NSDictionary` containing at least the keys `"timestamp"` (`Date`) and `"message"` (`String`).
    public func recentAlerts() -> NSArray {
        return synchronizationQueue.sync { alertHistory.copy() as? NSArray ?? [] }
    }

    /// Returns an immutable snapshot of tracked transfers keyed by study UID.
    /// - Returns: An `NSDictionary` whose values are scalar transfer snapshot dictionaries.
    public func recentActiveTransfers() -> NSDictionary {
        synchronizationQueue.sync {
            let snapshot = NSMutableDictionary()
            for (key, item) in _activeTransfers {
                snapshot[key] = [
                    "studyUID": item.studyUID,
                    "status": item.status.rawValue,
                    "transferSpeed": item.transferSpeed,
                    "progress": item.progress,
                    "totalImages": item.totalImages,
                    "transferredImages": item.transferredImages
                ] as NSDictionary
            }
            return snapshot.copy() as? NSDictionary ?? [:]
        }
    }

    /// Returns an immutable snapshot of collected performance metrics.
    /// - Returns: An `NSArray` copy of recent metric entries.
    public func recentPerformanceMetrics() -> NSArray {
        synchronizationQueue.sync { _performanceMetrics.copy() as? NSArray ?? [] }
    }

    /// Compiles aggregated monitoring metrics into a human-readable performance report and logs it with `NSLog`.
    /// 
    /// The report includes monitoring duration, average and peak transfer speeds, and total transfers computed from the stored `performanceMetrics`. If no metrics are available the method logs a notice and returns without producing a report.
    public func generatePerformanceReport() {
        let metrics = synchronizationQueue.sync { _performanceMetrics.copy() as? [NSDictionary] ?? [] }
        guard !metrics.isEmpty else {
            NSLog("[RealtimeMonitor] No metrics available for report")
            return
        }

        var report = "=== PERFORMANCE REPORT ===\n"
        let durationMinutes = Double(metrics.count) * updateInterval / 60.0
        report += String(format: "Monitoring Duration: %.1f minutes\n", durationMinutes)

        var averageSpeed = 0.0
        var peakSpeed = 0.0
        var totalTransfers = 0

        for metric in metrics {
            guard let status = metric["status"] as? NSDictionary else { continue }
            let speed = status["totalSpeed"] as? Double ?? 0.0
            averageSpeed += speed
            peakSpeed = max(peakSpeed, speed)
            totalTransfers += status["activeTransfers"] as? Int ?? 0
        }

        averageSpeed /= Double(metrics.count)
        report += String(format: "Average Speed: %.2f MB/s\n", averageSpeed)
        report += String(format: "Peak Speed: %.2f MB/s\n", peakSpeed)
        report += "Total Transfers: \(totalTransfers)\n"

        NSLog("%@", report)
    }

    /// Writes stored performance metrics to a CSV file at the specified file path.
    /// 
    /// The CSV contains the columns: `Timestamp`, `Active Transfers`, `Speed (MB/s)`, `CPU (%)`, `Memory (%)`, and `Disk (GB)`. Metrics that lack a valid `timestamp` or `status` entry are skipped; disk space is converted from bytes to gigabytes and formatted to two decimal places.
    /// - Parameters:
    ///   - path: File system path where the CSV will be written.
    public func exportMetrics(to path: String) {
        let metrics = synchronizationQueue.sync { _performanceMetrics.copy() as? [NSDictionary] ?? [] }
        var csv = "Timestamp,Active Transfers,Speed (MB/s),CPU (%),Memory (%),Disk (GB)\n"
        let formatter = ISO8601DateFormatter()

        for metric in metrics {
            guard let status = metric["status"] as? NSDictionary,
                  let timestamp = metric["timestamp"] as? Date else { continue }
            let line = String(
                format: "%@,%@,%@,%@,%@,%.2f\n",
                formatter.string(from: timestamp),
                status["activeTransfers"] as? NSNumber ?? 0,
                status["totalSpeed"] as? NSNumber ?? 0,
                status["cpuUsage"] as? NSNumber ?? 0,
                status["memoryUsage"] as? NSNumber ?? 0,
                (status["diskSpace"] as? Double ?? 0.0) / 1_073_741_824.0
            )
            csv.append(line)
        }

        do {
            try csv.write(toFile: path, atomically: true, encoding: .utf8)
        } catch {
            NSLog("[RealtimeMonitor] Failed to export metrics: %@", error.localizedDescription)
        }
    }

    /// Restarts the monitoring timer using the current `updateInterval`.
    /// 
    /// This recreates the repeating timer and begins monitoring with the existing configuration.
    private func restartTimer() {
        startMonitoring()
    }

    /// Appends a timestamped snapshot of the current system status to the stored metrics, trims the metrics history to 1000 entries, invokes the status update handler, and evaluates alerts.
    /// 
    /// The snapshot is recorded with a `"timestamp"` and `"status"` entry. After storing the snapshot, `statusUpdateHandler` is called with the latest status (if set) and `checkForAlerts(_:)` is invoked to process any alert conditions.
    private func updateMonitoringStatus() {
        let status = currentSystemStatus()
        synchronizationQueue.sync(flags: .barrier) {
            self._performanceMetrics.add([
                "timestamp": Date(),
                "status": status
            ])
            if self._performanceMetrics.count > 1000 {
                let range = NSRange(location: 0, length: self._performanceMetrics.count - 1000)
                self._performanceMetrics.removeObjects(in: range)
            }
        }

        statusUpdateHandler?(status)
        checkForAlerts(status)
    }

    /// Evaluates a system status snapshot and triggers alerts for high CPU, low disk space, or stalled transfers.
    /// 
    /// The function inspects `status` for specific keys and updates internal alerting state:
    /// - Triggers a "High CPU usage detected" alert if a real `cpuUsage` sample is present and > 80.0.
    /// - Triggers a "Low disk space warning" alert if `diskSpace` < 1,073,741,824 (1 GiB).
    /// - Detects a possible stalled transfer when `averageProgress` remains unchanged for `stalledProgressThreshold` consecutive checks and triggers a "Transfer may be stalled" alert. Updates `consecutiveUnchangedCount` and `lastAverageProgress` accordingly.
    /// - Parameters:
    ///   - status: A snapshot dictionary produced by `currentSystemStatus()` containing at least the numeric keys `cpuUsage`, `diskSpace`, and `averageProgress`.
    private func checkForAlerts(_ status: NSDictionary) {
        if let cpu = status["cpuUsage"] as? Double, cpu > 80.0 {
            triggerAlert("High CPU usage detected")
        }

        let diskSpace = status["diskSpace"] as? Double ?? 0
        if diskSpace < 1_073_741_824 {
            triggerAlert("Low disk space warning")
        }

        let averageProgress = status["averageProgress"] as? Double ?? 0
        if averageProgress <= 0 || averageProgress >= 100 {
            consecutiveUnchangedCount = 0
        } else if averageProgress == lastAverageProgress {
            consecutiveUnchangedCount += 1
        } else {
            consecutiveUnchangedCount = 0
        }

        if consecutiveUnchangedCount >= stalledProgressThreshold {
            triggerAlert("Transfer may be stalled")
            consecutiveUnchangedCount = 0
        }
        lastAverageProgress = averageProgress
    }

    /// Emits an alert with the provided message, notifies the optional alert handler, and records a timestamped entry in the monitor's alert history.
    /// - Parameter message: The alert text to deliver and store.
    private func triggerAlert(_ message: String) {
        NSLog("[RealtimeMonitor] ALERT: %@", message)
        alertHandler?(message)
        synchronizationQueue.async(flags: .barrier) {
            self.alertHistory.add([
                "timestamp": Date(),
                "message": message
            ])
        }
    }

    /// Returns CPU usage when real sampling is available.
    ///
    /// This monitor currently does not sample CPU ticks, so returning `nil`
    /// keeps alerting from treating the previous placeholder as a real signal.
    private func cpuUsage() -> Double? {
        nil
    }

    /// Estimates the current process memory usage as a percentage.
    ///
    /// This is an approximate placeholder metric that derives usage from total physical memory using a fixed heuristic; it clamps the result to the range 0–100.
    /// - Returns: A `Double` representing the estimated used memory percentage (0 to 100).
    private func memoryUsage() -> Double {
        // Stub metric: this is an approximate placeholder until vm_statistics64
        // based memory accounting is wired in.
        let totalMemory = Double(ProcessInfo.processInfo.physicalMemory)
        let usedMemory = totalMemory * 0.45
        let percentage = (usedMemory / totalMemory) * 100.0
        return min(max(percentage, 0), 100)
    }

    /// Available free disk space on the filesystem containing the user's home directory.
    /// - Returns: The number of free bytes available on that filesystem, or `0` if the value cannot be determined.
    private func availableDiskSpace() -> Double {
        do {
            let attributes = try FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
            if let freeSize = attributes[.systemFreeSize] as? NSNumber {
                return freeSize.doubleValue
            }
        } catch {
            NSLog("[RealtimeMonitor] Failed to read disk space: %@", error.localizedDescription)
        }
        return 0
    }
}
