import Foundation
import Testing
@testable import IsiXBackupCore

@Suite struct BackupHistoryTests {
    func report(_ results: [StudyResult], node: String = "PACS@pacs:104") -> BackupReport {
        BackupReport(destinationNodeID: node, startedAt: Date(timeIntervalSince1970: 100),
                     finishedAt: Date(timeIntervalSince1970: 200), totalStudies: results.count,
                     results: results, wasCancelled: false)
    }

    @Test func recordsCompleteStudiesAndForgetsFailedOnes() {
        var history = BackupHistory(studies: ["PACS@pacs:104": ["3": .init(date: .distantPast, instanceCount: 9)]])
        history.record(report([
            StudyResult(study: BackupStudy(studyInstanceUID: "1"), outcome: .sent(instances: 5), attempts: 1, localInstanceCount: 5),
            StudyResult(study: BackupStudy(studyInstanceUID: "2"), outcome: .skipped(.alreadyOnDestination), attempts: 1, localInstanceCount: 7),
            StudyResult(study: BackupStudy(studyInstanceUID: "3"), outcome: .failed(BackupFailure(stage: .sending, message: "x")), attempts: 3)
        ]), scheduled: true)
        #expect(history.knownInstanceCounts(for: "PACS@pacs:104") == ["1": 5, "2": 7])
        #expect(history.knownInstanceCounts(for: "OTHER@h:1").isEmpty)
        let run = try! #require(history.lastRun(to: "PACS@pacs:104"))
        #expect(run.sent == 1 && run.skipped == 1 && run.failed == 1 && run.wasScheduled)
        history.forget(destinationNodeID: "PACS@pacs:104")
        #expect(history.knownInstanceCounts(for: "PACS@pacs:104").isEmpty)
    }

    @Test func keepsOnlyTheRecentRuns() {
        var history = BackupHistory()
        for _ in 0..<(BackupHistory.maximumRuns + 5) { history.record(report([]), scheduled: false) }
        #expect(history.runs.count == BackupHistory.maximumRuns)
    }

    @Test func storeRoundTripsAsJSON() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = BackupHistoryStore(fileURL: folder.appendingPathComponent("history.json"))
        #expect(try store.load().history == BackupHistory())
        var history = BackupHistory()
        history.record(report([StudyResult(study: BackupStudy(studyInstanceUID: "1"), outcome: .sent(instances: 2),
                                           attempts: 1, finishedAt: Date(timeIntervalSince1970: 150), localInstanceCount: 2)]),
                       scheduled: false)
        try store.save(history)
        let text = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(text.contains("\"instanceCount\" : 2"))
        #expect(try store.load().history == history)
    }

    @Test func tamperedFileIsKeptAsideNotDecoded() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("history.json")
        // A keyed archive, as the 1.x plugin wrote, is not accepted.
        let archive = try NSKeyedArchiver.archivedData(withRootObject: ["a": 1] as NSDictionary, requiringSecureCoding: true)
        try archive.write(to: url)
        let result = try BackupHistoryStore(fileURL: url).load()
        #expect(result.history == BackupHistory())
        #expect(result.preservedUnreadableFile?.lastPathComponent.hasPrefix("history.unreadable-") == true)
    }
}

@Suite struct BackupScheduleTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return calendar
    }

    func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    @Test func nextRunIsTodayOrTomorrow() {
        let schedule = BackupSchedule(isEnabled: true, hour: 2, minute: 30)
        #expect(schedule.nextRun(after: date(25, 1, 0), calendar: calendar) == date(25, 2, 30))
        #expect(schedule.nextRun(after: date(25, 2, 30), calendar: calendar) == date(26, 2, 30))
        #expect(schedule.nextRun(after: date(25, 23, 59), calendar: calendar) == date(26, 2, 30))
    }

    @Test func offScheduleNeverRuns() {
        #expect(BackupSchedule(isEnabled: false).nextRun(after: Date()) == nil)
    }

    @Test func valuesAreClamped() {
        let schedule = BackupSchedule(isEnabled: true, hour: 30, minute: -4)
        #expect(schedule.hour == 23 && schedule.minute == 0)
    }
}

@Suite struct IncrementalBackupTests {
    init() { TestStrings.useEnglish() }

    @Test func unchangedStudiesAreSkippedWithoutAskingTheDestination() async {
        let local = [study("1", 3, 2), study("2", 4)]
        let destination = FakeDestination(local: local)
        var settings = BackupSettings(verification: .studyLevel, verifyAfterSending: false)
        settings.skipUnchangedStudies = true
        // Study 1 was backed up with 5 instances; study 2 had 3 then, has 4 now.
        let engine = BackupEngine(catalog: FakeCatalog(local), transport: destination,
                                  configuration: configuration(settings, known: ["1": 5, "2": 3]))
        let report = await engine.run(studies: backupStudies(local))
        let outcomes = Dictionary(uniqueKeysWithValues: report.results.map { ($0.study.studyInstanceUID, $0.outcome) })
        #expect(outcomes["1"] == .skipped(.unchangedSinceLastBackup))
        #expect(outcomes["2"] == .sent(instances: 4))
        #expect(destination.state.withLock { $0.queries } == ["study:2"])
        #expect(report.results.first { $0.study.studyInstanceUID == "2" }?.localInstanceCount == 4)
    }

    @Test func knownCountsAreIgnoredWhenIncrementalIsOff() async {
        let local = [study("1", 5)]
        let destination = FakeDestination(local: local)
        let engine = BackupEngine(catalog: FakeCatalog(local), transport: destination,
                                  configuration: configuration(BackupSettings(verification: .none, verifyAfterSending: false),
                                                               known: ["1": 5]))
        let report = await engine.run(studies: backupStudies(local))
        #expect(report.results.map(\.outcome) == [.sent(instances: 5)])
    }
}
