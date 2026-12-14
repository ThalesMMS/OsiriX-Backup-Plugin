import Foundation
import Testing
@testable import IsiXBackupCore

/// The answers of real-world-shaped C-FINDs (Tests/.../Fixtures/cfind), read
/// into what the destination holds: the "is it already there?" decision.
@Suite struct RemoteInventoryFixtureTests {
    static let study = "1.2.826.0.1.3680043.8.498.1"

    static func fixture(_ name: String) throws -> [QueryMatch] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/cfind"))
        return try JSONDecoder().decode([QueryMatch].self, from: Data(contentsOf: url))
    }

    @Test func matchWithCount() throws {
        #expect(RemoteInventory.studyPresence(of: Self.study, in: try Self.fixture("study-match")) == .present(instances: 152))
    }

    @Test func noMatch() throws {
        #expect(RemoteInventory.studyPresence(of: Self.study, in: try Self.fixture("study-no-match")) == .absent)
    }

    @Test func matchWithoutCountIsPresentWithUnknownCount() throws {
        #expect(RemoteInventory.studyPresence(of: Self.study, in: try Self.fixture("study-match-without-counts")) == .present(instances: nil))
    }

    @Test func malformedCountsAreUnknownNotZero() throws {
        #expect(RemoteInventory.studyPresence(of: Self.study, in: try Self.fixture("study-malformed-counts")) == .present(instances: nil))
    }

    @Test func otherStudiesAreIgnoredAndDuplicatesTakeTheLargestCount() throws {
        let matches = try Self.fixture("study-duplicates-and-other-studies")
        #expect(RemoteInventory.studyPresence(of: Self.study, in: matches) == .present(instances: 152))
    }

    @Test func aNodeThatIgnoresTheFilterDoesNotMakeTheStudyPresent() throws {
        #expect(RemoteInventory.studyPresence(of: Self.study, in: try Self.fixture("study-other-study-only")) == .absent)
    }

    @Test func seriesLevelAnswers() throws {
        let presence = RemoteInventory.seriesPresence(ofStudy: Self.study, in: try Self.fixture("series-partial"))
        #expect(presence == [
            "\(Self.study).1": .present(instances: 150),
            "\(Self.study).2": .present(instances: 1)
        ])
    }

    @Test func seriesWithoutCounts() throws {
        let presence = RemoteInventory.seriesPresence(ofStudy: Self.study, in: try Self.fixture("series-without-counts"))
        #expect(presence == ["\(Self.study).1": .present(instances: nil)])
    }

    @Test(arguments: [
        ("12", 12), (" 12 ", 12), ("+7", 7), ("152\\153", 152), ("0", 0),
    ] as [(String, Int)])
    func integerStrings(text: String, value: Int) {
        #expect(RemoteInventory.instanceCount(from: text) == value)
    }

    @Test(arguments: ["", "   ", "abc", "-1", "1.5", "\0"])
    func notIntegerStrings(text: String) {
        #expect(RemoteInventory.instanceCount(from: text) == nil)
    }

    @Test func decisionsFromFixtures() throws {
        let local = LocalStudyContents(studyInstanceUID: Self.study, series: [
            LocalSeries(seriesInstanceUID: "\(Self.study).1", instanceCount: 151),
            LocalSeries(seriesInstanceUID: "\(Self.study).2", instanceCount: 1),
            LocalSeries(seriesInstanceUID: "\(Self.study).3", instanceCount: 4)
        ])
        // 152 remote vs 156 local: send the study.
        let study = RemoteInventory.studyPresence(of: Self.study, in: try Self.fixture("study-match"))
        #expect(BackupPlanner.plan(local: local, studyPresence: study) == .sendStudy)
        // Series 1 has 150 of 151, series 3 is missing.
        let series = RemoteInventory.seriesPresence(ofStudy: Self.study, in: try Self.fixture("series-partial"))
        #expect(BackupPlanner.plan(local: local, seriesPresence: series) == .sendSeries(["\(Self.study).1", "\(Self.study).3"]))
    }
}
