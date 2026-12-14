import Foundation
import Synchronization
@testable import IsiXBackupCore

/// A local database of studies, by Study Instance UID.
final class FakeCatalog: BackupCatalog {
    let studies: Mutex<[String: LocalStudyContents]>
    let errors: Mutex<[String: [Error]]>
    let reads = Mutex<[String]>([])

    init(_ studies: [LocalStudyContents], errors: [String: [Error]] = [:]) {
        self.studies = Mutex(Dictionary(uniqueKeysWithValues: studies.map { ($0.studyInstanceUID, $0) }))
        self.errors = Mutex(errors)
    }

    func contents(ofStudy studyInstanceUID: String) async throws -> LocalStudyContents {
        reads.withLock { $0.append(studyInstanceUID) }
        if let error = errors.withLock({ $0[studyInstanceUID]?.isEmpty == false ? $0[studyInstanceUID]!.removeFirst() : nil }) {
            throw error
        }
        guard let study = studies.withLock({ $0[studyInstanceUID] }) else {
            throw BackupServiceError.notFound(studyInstanceUID)
        }
        return study
    }
}

/// A destination that stores what it is sent, counting instances per series.
final class FakeDestination: BackupTransport {
    struct State {
        /// Study → series → instances held.
        var held: [String: [String: Int]] = [:]
        var sendErrors: [Error] = []
        var queryErrors: [Error] = []
        /// When set, each send accepts only this many files and refuses the rest.
        var acceptLimit: Int?
        var reportsCounts = true
        /// Answers sends as accepted but keeps nothing, as a broken archive would.
        var forgetsSends = false
        var requests: [SendRequest] = []
        var queries: [String] = []
        var concurrentSends = 0
        var maxConcurrentSends = 0
        var sendDelay: Duration = .zero
    }

    let state: Mutex<State>
    let local: [String: LocalStudyContents]

    init(local: [LocalStudyContents], configure: (inout State) -> Void = { _ in }) {
        self.local = Dictionary(uniqueKeysWithValues: local.map { ($0.studyInstanceUID, $0) })
        var initial = State()
        configure(&initial)
        state = Mutex(initial)
    }

    func send(_ request: SendRequest, to nodeID: String) async throws -> SendOutcome {
        let delay = state.withLock { state -> Duration in
            state.requests.append(request)
            state.concurrentSends += 1
            state.maxConcurrentSends = max(state.maxConcurrentSends, state.concurrentSends)
            return state.sendDelay
        }
        defer { state.withLock { $0.concurrentSends -= 1 } }
        if delay > .zero { try await Task.sleep(for: delay) }
        if let error = state.withLock({ $0.sendErrors.isEmpty ? nil : $0.sendErrors.removeFirst() }) { throw error }

        var series: [(study: String, series: LocalSeries)] = []
        for uid in request.studyInstanceUIDs {
            for s in local[uid]?.series ?? [] { series.append((uid, s)) }
        }
        for uid in request.seriesInstanceUIDs {
            for study in local.values {
                if let s = study.series.first(where: { $0.seriesInstanceUID == uid }) { series.append((study.studyInstanceUID, s)) }
            }
        }
        return state.withLock { state in
            var budget = state.acceptLimit ?? Int.max
            var sent = 0, failed = 0
            for (study, s) in series {
                let accepted = min(budget, s.instanceCount)
                budget -= accepted
                sent += accepted
                failed += s.instanceCount - accepted
                if !state.forgetsSends {
                    state.held[study, default: [:]][s.seriesInstanceUID] = max(state.held[study]?[s.seriesInstanceUID] ?? 0, accepted)
                }
            }
            return SendOutcome(sent: sent, failed: failed, failureReason: failed > 0 ? "Out of resources" : nil)
        }
    }

    func findStudies(studyInstanceUID: String, on nodeID: String) async throws -> [QueryMatch] {
        try state.withLock { state in
            state.queries.append("study:\(studyInstanceUID)")
            if !state.queryErrors.isEmpty { throw state.queryErrors.removeFirst() }
            guard let series = state.held[studyInstanceUID] else { return [] }
            var match = ["StudyInstanceUID": studyInstanceUID]
            if state.reportsCounts { match["NumberOfStudyRelatedInstances"] = String(series.values.reduce(0, +)) }
            return [match]
        }
    }

    func findSeries(studyInstanceUID: String, on nodeID: String) async throws -> [QueryMatch] {
        try state.withLock { state in
            state.queries.append("series:\(studyInstanceUID)")
            if !state.queryErrors.isEmpty { throw state.queryErrors.removeFirst() }
            return (state.held[studyInstanceUID] ?? [:]).map { uid, count in
                var match = ["StudyInstanceUID": studyInstanceUID, "SeriesInstanceUID": uid]
                if state.reportsCounts { match["NumberOfSeriesRelatedInstances"] = String(count) }
                return match
            }
        }
    }
}

func study(_ uid: String, _ counts: Int...) -> LocalStudyContents {
    LocalStudyContents(studyInstanceUID: uid, series: counts.enumerated().map {
        LocalSeries(seriesInstanceUID: "\(uid).\($0.offset + 1)", instanceCount: $0.element)
    })
}

func configuration(_ settings: BackupSettings = BackupSettings(), known: [String: Int] = [:]) -> BackupConfiguration {
    BackupConfiguration(destinationNodeID: "PACS@pacs:104", settings: settings, knownInstanceCounts: known,
                        retryDelay: { _ in .zero })
}

func backupStudies(_ contents: [LocalStudyContents]) -> [BackupStudy] {
    contents.map { BackupStudy(studyInstanceUID: $0.studyInstanceUID) }
}
