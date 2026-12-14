import Testing
@testable import IsiXBackupCore

@Suite struct BackupPlannerTests {
    let local = LocalStudyContents(studyInstanceUID: "1.2", series: [
        LocalSeries(seriesInstanceUID: "1.2.1", instanceCount: 10),
        LocalSeries(seriesInstanceUID: "1.2.2", instanceCount: 5)
    ])

    @Test func studyLevel() {
        #expect(BackupPlanner.plan(local: local, studyPresence: .absent) == .sendStudy)
        #expect(BackupPlanner.plan(local: local, studyPresence: .present(instances: 14)) == .sendStudy)
        #expect(BackupPlanner.plan(local: local, studyPresence: .present(instances: 15)) == .skip(.alreadyOnDestination))
        #expect(BackupPlanner.plan(local: local, studyPresence: .present(instances: nil)) == .sendStudy)
    }

    @Test func seriesLevel() {
        #expect(BackupPlanner.plan(local: local, seriesPresence: [:]) == .sendStudy)
        #expect(BackupPlanner.plan(local: local, seriesPresence: ["1.2.1": .present(instances: 10)]) == .sendSeries(["1.2.2"]))
        #expect(BackupPlanner.plan(local: local, seriesPresence: [
            "1.2.1": .present(instances: 10), "1.2.2": .present(instances: 5)
        ]) == .skip(.alreadyOnDestination))
    }

    @Test func emptyStudyHasNothingToSend() {
        let empty = LocalStudyContents(studyInstanceUID: "1.3", series: [LocalSeries(seriesInstanceUID: "1.3.1", instanceCount: 0)])
        #expect(BackupPlanner.plan(local: empty, studyPresence: .absent) == .skip(.nothingToSend))
        #expect(BackupPlanner.plan(local: empty, seriesPresence: [:]) == .skip(.nothingToSend))
    }
}
