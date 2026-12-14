import Foundation
import Testing
@testable import IsiXBackupCore

@Suite struct BackupReportFormatterTests {
    let failed = StudyResult(
        study: BackupStudy(studyInstanceUID: "1.2.3", studyDescription: "CT CHEST"),
        outcome: .failed(BackupFailure(stage: .sending, message: "Association rejected", sentInstances: 3, failedInstances: 2)),
        attempts: 3
    )

    init() { TestStrings.useEnglish() }

    @Test func studyTitleFallsBackToTheUID() {
        #expect(BackupReportFormatter.title(of: BackupStudy(studyInstanceUID: "9.9")) == "9.9")
        #expect(BackupReportFormatter.title(of: BackupStudy(studyInstanceUID: "9.9", studyDescription: "  ")) == "9.9")
        #expect(BackupReportFormatter.title(of: failed.study) == "CT CHEST")
    }

    @Test func failureNamesItsStageMessageAndFiles() {
        let text = BackupReportFormatter.describe(try! #require(failed.failure))
        #expect(text == "Sending: Association rejected (3 of 5 files sent)")
    }

    @Test func reportListsEveryFailedStudy() {
        let report = BackupReport(
            destinationNodeID: "PACS@h:104", startedAt: Date(timeIntervalSince1970: 0),
            finishedAt: Date(timeIntervalSince1970: 65), totalStudies: 3,
            results: [StudyResult(study: BackupStudy(studyInstanceUID: "1.1"), outcome: .sent(instances: 4), attempts: 1), failed],
            wasCancelled: true
        )
        #expect(report.status == .cancelled)
        #expect(report.notProcessedCount == 1)
        let text = BackupReportFormatter.text(for: report, destinationName: "PACS")
        #expect(text.contains("1.2.3"))
        #expect(text.contains("Association rejected"))
        #expect(text.contains("- CT CHEST [1.2.3], 3 attempts: Sending: Association rejected (3 of 5 files sent)"))
        #expect(text.contains("Studies: 3; sent: 1; skipped: 0; failed: 1; not processed: 1."))
        #expect(text.contains("Backup stopped: 2 of 3 studies processed."))
        #expect(!text.contains("[1.1]"))
    }
}
