import Foundation
import Synchronization
import Testing
@testable import IsiXBackupCore

/// The run's state machine: what is sent, skipped, retried, failed, stopped,
/// paused and cancelled.
@Suite struct BackupEngineTests {
    init() { TestStrings.useEnglish() }

    func run(_ local: [LocalStudyContents], settings: BackupSettings,
             catalog: FakeCatalog? = nil, destination: FakeDestination) async -> BackupReport {
        let engine = BackupEngine(catalog: catalog ?? FakeCatalog(local), transport: destination,
                                  configuration: configuration(settings))
        return await engine.run(studies: backupStudies(local))
    }

    func outcomes(_ report: BackupReport) -> [String: StudyOutcome] {
        Dictionary(uniqueKeysWithValues: report.results.map { ($0.study.studyInstanceUID, $0.outcome) })
    }

    @Test func sendsEveryStudyWithoutVerification() async {
        let local = [study("1", 2), study("2", 3, 1)]
        let destination = FakeDestination(local: local)
        let report = await run(local, settings: BackupSettings(verification: .none, verifyAfterSending: false), destination: destination)
        #expect(outcomes(report) == ["1": .sent(instances: 2), "2": .sent(instances: 4)])
        #expect(report.status == .succeeded)
        #expect(destination.state.withLock { $0.queries }.isEmpty)
    }

    @Test func studyLevelSkipsWhatTheDestinationHolds() async {
        let local = [study("1", 2), study("2", 3)]
        let destination = FakeDestination(local: local) { $0.held = ["1": ["1.1": 2], "2": ["2.1": 1]] }
        let report = await run(local, settings: BackupSettings(verification: .studyLevel), destination: destination)
        #expect(outcomes(report) == ["1": .skipped(.alreadyOnDestination), "2": .sent(instances: 3)])
        #expect(destination.state.withLock { $0.requests } == [SendRequest(studyInstanceUIDs: ["2"])])
    }

    @Test func seriesLevelSendsOnlyMissingSeries() async {
        let local = [study("1", 10, 5, 2)]
        let destination = FakeDestination(local: local) { $0.held = ["1": ["1.1": 10, "1.2": 4]] }
        let report = await run(local, settings: BackupSettings(verification: .seriesLevel), destination: destination)
        #expect(outcomes(report) == ["1": .sent(instances: 7)])
        #expect(destination.state.withLock { $0.requests } == [SendRequest(seriesInstanceUIDs: ["1.2", "1.3"])])
    }

    @Test func emptyStudyIsSkipped() async {
        let local = [study("1", 0)]
        let report = await run(local, settings: BackupSettings(), destination: FakeDestination(local: local))
        #expect(outcomes(report) == ["1": .skipped(.nothingToSend)])
    }

    @Test func networkErrorsAreRetried() async {
        let local = [study("1", 3)]
        let destination = FakeDestination(local: local) { $0.sendErrors = [BackupServiceError.network("timeout")] }
        let report = await run(local, settings: BackupSettings(verification: .none, maxAttempts: 3), destination: destination)
        #expect(outcomes(report) == ["1": .sent(instances: 3)])
        #expect(report.results.first?.attempts == 2)
    }

    @Test func failureAfterTheLastAttemptKeepsTheReason() async {
        let local = [study("1", 3)]
        let destination = FakeDestination(local: local) {
            $0.queryErrors = Array(repeating: BackupServiceError.network("Association rejected"), count: 5)
        }
        let report = await run(local, settings: BackupSettings(verification: .studyLevel, maxAttempts: 2), destination: destination)
        let result = try! #require(report.results.first)
        #expect(result.attempts == 2)
        #expect(result.failure == BackupFailure(stage: .queryingDestination, message: "Association rejected"))
        #expect(report.status == .finishedWithFailures)
    }

    @Test func errorsThatCannotPassAreNotRetried() async {
        let local = [study("1", 3)]
        let catalog = FakeCatalog(local, errors: ["1": [BackupServiceError.notFound("gone")]])
        let report = await run(local, settings: BackupSettings(maxAttempts: 5), catalog: catalog,
                               destination: FakeDestination(local: local))
        #expect(report.results.first?.attempts == 1)
        #expect(report.results.first?.failure?.stage == .readingDatabase)
        #expect(report.results.first?.failure?.isRetryable == false)
    }

    @Test func partialSendFailsTheStudyWithItsFileCounts() async {
        let local = [study("1", 5)]
        let destination = FakeDestination(local: local) { $0.acceptLimit = 3 }
        let report = await run(local, settings: BackupSettings(verification: .none, verifyAfterSending: false, maxAttempts: 1),
                               destination: destination)
        let failure = try! #require(report.results.first?.failure)
        #expect(failure.stage == .sending)
        #expect(failure.sentInstances == 3 && failure.failedInstances == 2)
        #expect(failure.message == "Out of resources")
    }

    @Test func retryAfterPartialSendSendsOnlyWhatIsMissing() async {
        let local = [study("1", 4, 4)]
        let destination = FakeDestination(local: local) { $0.acceptLimit = 4 }
        let report = await run(local, settings: BackupSettings(verification: .seriesLevel, maxAttempts: 2), destination: destination)
        #expect(outcomes(report) == ["1": .sent(instances: 4)])
        #expect(destination.state.withLock { $0.requests } == [SendRequest(studyInstanceUIDs: ["1"]), SendRequest(seriesInstanceUIDs: ["1.2"])])
    }

    @Test func checkAfterSendingCatchesADestinationThatKeepsNothing() async {
        let local = [study("1", 5)]
        let destination = FakeDestination(local: local) { $0.forgetsSends = true }
        let report = await run(local, settings: BackupSettings(verification: .none, verifyAfterSending: true, maxAttempts: 1),
                               destination: destination)
        let failure = try! #require(report.results.first?.failure)
        #expect(failure.stage == .verifying)
        #expect(failure.message == "After sending, the destination does not list the study.")
        #expect(failure.sentInstances == 5)
    }

    @Test func unusableDestinationStopsTheRun() async {
        let local = (1...6).map { study("\($0)", 1) }
        let destination = FakeDestination(local: local) {
            $0.sendErrors = [BackupServiceError.destinationUnavailable("The node is not configured.")]
        }
        let report = await run(local, settings: BackupSettings(verification: .none, verifyAfterSending: false,
                                                                maxAttempts: 3, maxConcurrentStudies: 1),
                               destination: destination)
        #expect(report.status == .stopped)
        #expect(report.stopReason == "The node is not configured.")
        #expect(report.results.count == 1)
        #expect(report.results.first?.attempts == 1)
        #expect(report.notProcessedCount == 5)
    }

    @Test(arguments: [1, 2, 4])
    func concurrencyStaysWithinTheLimit(limit: Int) async {
        let local = (1...10).map { study("\($0)", 1) }
        let destination = FakeDestination(local: local) { $0.sendDelay = .milliseconds(20) }
        let report = await run(local, settings: BackupSettings(verification: .none, verifyAfterSending: false,
                                                                maxConcurrentStudies: limit),
                               destination: destination)
        #expect(report.sentCount == 10)
        let maximum = destination.state.withLock { $0.maxConcurrentSends }
        #expect(maximum <= limit)
        if limit > 1 { #expect(maximum > 1) }
    }

    @Test func eventsEndWithTheFinalProgressAndFinish() async {
        let local = [study("1", 1), study("2", 0)]
        let engine = BackupEngine(catalog: FakeCatalog(local), transport: FakeDestination(local: local),
                                  configuration: configuration(BackupSettings(verification: .none, verifyAfterSending: false)))
        let collected = Task { () -> [BackupEvent] in
            var events: [BackupEvent] = []
            for await event in engine.events { events.append(event) }
            return events
        }
        _ = await engine.run(studies: backupStudies(local))
        let events = await collected.value
        let finished = events.compactMap { if case .studyFinished(let result) = $0 { result.study.studyInstanceUID } else { nil } }
        #expect(Set(finished) == ["1", "2"])
        guard case .progress(let last)? = events.last else { Issue.record("no final progress"); return }
        #expect(last.total == 2 && last.sent == 1 && last.skipped == 1 && last.inProgress.isEmpty)
        #expect(last.fractionCompleted == 1)
    }

    @Test func anEngineRunsOnce() async {
        let local = [study("1", 1)]
        let engine = BackupEngine(catalog: FakeCatalog(local), transport: FakeDestination(local: local),
                                  configuration: configuration(BackupSettings(verification: .none, verifyAfterSending: false)))
        #expect(await engine.run(studies: backupStudies(local)).sentCount == 1)
        let second = await engine.run(studies: backupStudies(local))
        #expect(second.totalStudies == 0 && second.results.isEmpty)
    }

    @Test func pauseHoldsStudiesBackUntilResume() async throws {
        let local = (1...3).map { study("\($0)", 1) }
        let destination = FakeDestination(local: local)
        let engine = BackupEngine(catalog: FakeCatalog(local), transport: destination,
                                  configuration: configuration(BackupSettings(verification: .none, verifyAfterSending: false)))
        await engine.pause()
        let running = Task { await engine.run(studies: backupStudies(local)) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(destination.state.withLock { $0.requests }.isEmpty)
        await engine.resume()
        let report = await running.value
        #expect(report.sentCount == 3)
    }

    @Test func cancellingAPausedRunEndsIt() async throws {
        let local = (1...3).map { study("\($0)", 1) }
        let destination = FakeDestination(local: local)
        let engine = BackupEngine(catalog: FakeCatalog(local), transport: destination,
                                  configuration: configuration(BackupSettings(verification: .none, verifyAfterSending: false)))
        await engine.pause()
        let running = Task { await engine.run(studies: backupStudies(local)) }
        try await Task.sleep(for: .milliseconds(50))
        running.cancel()
        let report = await running.value
        #expect(report.status == .cancelled)
        #expect(report.results.isEmpty)
        #expect(report.notProcessedCount == 3)
        #expect(destination.state.withLock { $0.requests }.isEmpty)
    }
}

@Suite struct PauseGateTests {
    @Test func waitReturnsAtOnceWhenOpen() async {
        await PauseGate().wait()
    }

    @Test func openForGoodReleasesWaitersAndNeverPausesAgain() async throws {
        let gate = PauseGate()
        gate.pause()
        let waiter = Task { await gate.wait() }
        try await Task.sleep(for: .milliseconds(20))
        gate.openForGood()
        await waiter.value
        gate.pause()
        #expect(!gate.isPaused)
    }

    @Test func manyWaitersAreAllReleased() async {
        let gate = PauseGate()
        gate.pause()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<50 { group.addTask { await gate.wait() } }
            try? await Task.sleep(for: .milliseconds(20))
            gate.resume()
        }
        #expect(!gate.isPaused)
    }
}

/// How errors are classified: retry the study, or stop the run.
@Suite struct ErrorClassificationTests {
    init() { TestStrings.useEnglish() }

    @Test(arguments: [
        (BackupServiceError.network("x"), true, false),
        (BackupServiceError.database("x"), true, false),
        (BackupServiceError.notFound("x"), false, false),
        (BackupServiceError.invalid("x"), false, false),
        (BackupServiceError.destinationUnavailable("x"), false, true),
        (BackupServiceError.notPermitted("x"), false, true)
    ])
    func serviceErrors(error: BackupServiceError, retryable: Bool, stops: Bool) {
        #expect(error.isRetryable == retryable)
        #expect(error.stopsRun == stops)
        let failure = BackupEngine.failure(from: error, stage: .sending)
        #expect(failure.isRetryable == retryable && failure.stopsRun == stops && failure.message == "x")
    }

    @Test func otherErrorsAreRetriedWithTheirDescription() {
        let failure = BackupEngine.failure(from: CocoaError(.fileReadNoPermission), stage: .readingDatabase)
        #expect(failure.isRetryable && !failure.stopsRun)
        #expect(failure.stage == .readingDatabase)
        #expect(!failure.message.isEmpty)
    }

    @Test func aFailureKeepsItsOwnStage() {
        let original = BackupFailure(stage: .verifying, message: "m")
        #expect(BackupEngine.failure(from: original, stage: .sending) == original)
    }
}

@Suite struct BackupSetupTests {
    init() { TestStrings.useEnglish() }

    let nodes = [
        BackupDestination(id: "A@a:104", name: "Archive", aeTitle: "A", host: "a", port: 104, acceptsSend: true, acceptsQuery: true),
        BackupDestination(id: "B@b:104", name: "", aeTitle: "B", host: "b", port: 104, acceptsSend: true, acceptsQuery: false),
        BackupDestination(id: "C@c:104", name: "C", aeTitle: "C", host: "c", port: 104, acceptsSend: false, acceptsQuery: true)
    ]

    @Test func validDestination() throws {
        #expect(try BackupSetupError.validatedDestination(for: BackupSettings(destinationNodeID: "A@a:104"), among: nodes).id == "A@a:104")
    }

    @Test func problemsSayWhatToDo() {
        #expect(throws: BackupSetupError.noDestination) {
            try BackupSetupError.validatedDestination(for: BackupSettings(), among: nodes)
        }
        #expect(throws: BackupSetupError.destinationNotFound("Z@z:1")) {
            try BackupSetupError.validatedDestination(for: BackupSettings(destinationNodeID: "Z@z:1"), among: nodes)
        }
        #expect(throws: BackupSetupError.destinationCannotSend("C (C@c:104)")) {
            try BackupSetupError.validatedDestination(for: BackupSettings(destinationNodeID: "C@c:104"), among: nodes)
        }
        #expect(throws: BackupSetupError.destinationCannotQuery("B@b:104")) {
            try BackupSetupError.validatedDestination(for: BackupSettings(destinationNodeID: "B@b:104"), among: nodes)
        }
        #expect(BackupSetupError.destinationCannotQuery("B@b:104").errorDescription?.hasPrefix("B@b:104 does not have Query/Retrieve") == true)
    }

    @Test func queryIsNotNeededWhenVerificationIsOff() throws {
        let settings = BackupSettings(destinationNodeID: "B@b:104", verification: .none, verifyAfterSending: false)
        #expect(try BackupSetupError.validatedDestination(for: settings, among: nodes).id == "B@b:104")
    }
}
