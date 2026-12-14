import Foundation
import Testing
@testable import IsiXBackupCore

private actor FileDestination: BackupTransport {
    var requests: [[URL]] = []
    let mutate: Bool
    let count: Int?

    init(mutate: Bool = false, count: Int? = 2) {
        self.mutate = mutate
        self.count = count
    }

    func send(_ request: SendRequest, to nodeID: String) throws -> SendOutcome {
        requests.append(request.files)
        if mutate, let first = request.files.first { try Data("modified".utf8).write(to: first) }
        return SendOutcome(sent: request.files.count, failed: 0)
    }

    func findStudies(studyInstanceUID: String, on nodeID: String) -> [QueryMatch] {
        var answer = ["StudyInstanceUID": studyInstanceUID]
        if let count { answer["NumberOfStudyRelatedInstances"] = String(count) }
        return [answer]
    }

    func findSeries(studyInstanceUID: String, on nodeID: String) -> [QueryMatch] { [] }
}

@Suite struct AdvancedBackupTests {
    let folder: URL
    let first: InstanceFile
    let second: InstanceFile

    init() throws {
        TestStrings.useEnglish()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        folder = try PluginStorage.prepare(directory: root).directory
        first = InstanceFile(series: "1.1", sop: "1.1.1", url: root.appendingPathComponent("a.dcm"))
        second = InstanceFile(series: "1.1", sop: "1.1.2", url: root.appendingPathComponent("b.dcm"))
        try Data("abc".utf8).write(to: first.url)
        try Data(repeating: 42, count: 1_200_000).write(to: second.url)
    }

    private func run(_ mode: BackupMode, history: BackupHistory = BackupHistory(), node: FileDestination = FileDestination(),
             verification: VerificationMode = .none, archive: Bool = false) async -> BackupReport {
        var contents = study("1", 2)
        contents.files = [first, first, second]
        var config = configuration(BackupSettings(verification: verification, maxAttempts: 1))
        config.mode = mode
        config.latest = history.studies[config.destinationNodeID] ?? [:]
        config.baseline = history.fullBackups[config.destinationNodeID] ?? [:]
        if archive { config.archiveDirectory = folder }
        let engine = BackupEngine(catalog: FakeCatalog([contents]), transport: node, configuration: config)
        return await engine.run(studies: backupStudies([contents]))
    }

    @Test func incrementalAndDifferentialUseSeparateBaselines() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var history = BackupHistory()
        let full = await run(.full)
        #expect(full.results.first?.outcome == .sent(instances: 2))
        #expect(full.results.first?.sentBytes == 1_200_003)
        history.record(full, scheduled: false, fullDatabaseBackup: true)
        #expect(await run(.incremental, history: history).skippedCount == 1)
        try Data("xyz".utf8).write(to: first.url)
        let node = FileDestination()
        let delta = await run(.incremental, history: history, node: node, verification: .studyLevel)
        #expect(await node.requests == [[first.url]])
        history.record(delta, scheduled: true)
        #expect(await run(.incremental, history: history).skippedCount == 1)
        #expect(await run(.differential, history: history).results.first?.outcome == .sent(instances: 1))
        let store = BackupHistoryStore(fileURL: folder.appendingPathComponent("history.json"))
        try store.save(history)
        let stored = try store.load().history
        #expect(await run(.differential, history: stored).results.first?.outcome == .sent(instances: 1))
        let beforeFailure = history.fullBackups
        let failed = await run(.full, node: FileDestination(mutate: true))
        #expect(failed.status == .finishedWithFailures)
        history.record(failed, scheduled: false, fullDatabaseBackup: true)
        #expect(history.fullBackups == beforeFailure)
        history.forget(destinationNodeID: full.destinationNodeID)
        #expect(history.fullBackups.isEmpty && history.studies.isEmpty)
    }

    @Test func digestIsOfFileBytesAndGzipCorruptionIsReported() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let report = await run(.full, archive: true)
        let digest = try #require(report.results.first?.manifest?[first.sop])
        #expect(digest.sha256 == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let copy = folder.appendingPathComponent(digest.sha256 + ".dcm.gz")
        try CompressedCopy.verify(copy, fingerprint: digest)
        #expect(try Data(contentsOf: copy).prefix(2) == Data([0x1f, 0x8b]))
        try Data("bad".utf8).write(to: copy)
        #expect(await run(.full, archive: true).failures.count == 1)
    }

    @Test func conflictsAndMidTransferEditsFail() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let conflict = InstanceFile(series: first.series, sop: first.sop, url: second.url)
        #expect(throws: BackupServiceError.self) { try Inventory([first, conflict]) }
        let report = await run(.full, node: FileDestination(mutate: true))
        #expect(report.failures.first?.failure?.stage == .verifying)
        #expect(report.failures.first?.manifest == nil)
    }

    @Test func countAloneCannotHideChangesOrProveCompleteness() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let report = await run(.full, node: FileDestination(count: nil), verification: .studyLevel)
        #expect(report.failures.first?.failure?.stage == .verifying)
        var history = BackupHistory()
        history.record(await run(.full), scheduled: false)
        try Data("ABC".utf8).write(to: first.url)
        let updated = await run(.full, history: history, verification: .studyLevel)
        #expect(updated.results.first?.outcome == .sent(instances: 1))
    }

    @Test func reportsProtectMarkupAndSpreadsheetCells() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var report = await run(.full)
        report.results.append(StudyResult(study: BackupStudy(studyInstanceUID: "2"),
                                          outcome: .failed(.init(stage: .sending, message: "=1,\"<script>")), attempts: 1))
        let csv = String(decoding: try ReportExport.csv.data(for: report), as: UTF8.self)
        #expect(csv.contains("'=1,\"\"<script>"))
        let html = String(decoding: try ReportExport.html.data(for: report), as: UTF8.self)
        #expect(!html.contains("<script>") && html.contains("&lt;script&gt;"))
        let json = try ReportExport.json.data(for: report)
        let document = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
        #expect((document["studies"] as? [[String: Any]])?.count == 2)
        #expect(!String(decoding: json, as: UTF8.self).contains(folder.path))
        let metrics = Throughput.summary(bytes: 2_000_000, instances: 2, elapsed: 1)
        #expect(metrics.contains("MB/s"))
    }
}

@Suite struct RecurrenceTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        return c
    }()

    func date(_ month: Int, _ day: Int, _ hour: Int = 2, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func weeklyMonthlyAndCron() {
        let weekly = BackupSchedule(isEnabled: true, frequency: .weekly, day: 2)
        let monthly = BackupSchedule(isEnabled: true, frequency: .monthly, day: 31)
        #expect(weekly.nextRun(after: date(12, 14), calendar: calendar) == date(12, 21))
        #expect(monthly.nextRun(after: date(1, 31), calendar: calendar) == date(3, 31))
        #expect(Cron("*/15 1-3 * * 1-5")?.next(after: date(12, 14), calendar: calendar) == date(12, 14, 2, 15))
        #expect(Cron("0 2 * 11,12 7")?.next(after: date(12, 14), calendar: calendar) == date(12, 20))
        #expect(Cron("0 2 15 * 7")?.next(after: date(12, 14), calendar: calendar) == date(12, 15))
        #expect(Cron("0 2 31 2 *")?.next(after: date(1, 1), calendar: calendar) == nil)
    }

    @Test(arguments: ["", "* * * *", "60 * * * *", "0 1 0 * *", "*/0 1 1 1 1", "1 2 * * 6-3", ", * * * *"])
    func rejectsInvalidCron(expression: String) { #expect(Cron(expression) == nil) }

    @Test func migratesOldSettings() throws {
        let json = #"{"skipUnchangedStudies":true,"schedule":{"isEnabled":true,"hour":5}}"#
        var settings = try JSONDecoder().decode(BackupSettings.self, from: Data(json.utf8))
        #expect(settings.mode == .incremental && settings.schedule.frequency == .daily)
        settings.mode = .differential
        settings.schedule = BackupSchedule(isEnabled: true, frequency: .cron, expression: "0 2 * * 1")
        settings.compressedCopies = true
        #expect(try JSONDecoder().decode(BackupSettings.self, from: JSONEncoder().encode(settings)) == settings)
    }
}
