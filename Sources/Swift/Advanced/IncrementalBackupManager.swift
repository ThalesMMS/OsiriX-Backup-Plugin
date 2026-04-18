import Foundation
#if canImport(OsiriXAPI)
import OsiriXAPI
#endif

@objcMembers
public final class OsiriXIncrementalBackupManager: NSObject {
    public var currentBackupType: OsiriXBackupType

    public var backupHistory: NSDictionary {
        mutableBackupHistory.copy() as? NSDictionary ?? [:]
    }

    public var studySnapshots: NSDictionary {
        mutableStudySnapshots.copy() as? NSDictionary ?? [:]
    }

    private let fileManager: FileManager
    private let historyURL: URL
    private let integrityValidator: OsiriXIntegrityValidator.Type
    private var mutableBackupHistory: NSMutableDictionary
    private var mutableStudySnapshots: NSMutableDictionary
    private var history: BackupHistory {
        didSet { updateHistoryCaches() }
    }

    public init(
        fileManager: FileManager = .default,
        integrityValidator: OsiriXIntegrityValidator.Type = OsiriXIntegrityValidator.self
    ) {
        self.fileManager = fileManager
        self.integrityValidator = integrityValidator
        self.currentBackupType = .full
        self.mutableBackupHistory = NSMutableDictionary()
        self.mutableStudySnapshots = NSMutableDictionary()
        let supportURL = OsiriXIncrementalBackupManager.applicationSupportDirectory()
        self.historyURL = supportURL.appendingPathComponent("backup_history.plist")
        self.history = BackupHistory()
        super.init()
        loadBackupHistory()
    }

    /// Selects studies that should be included in an incremental backup.
    /// 
    /// If `lastBackupDate` is `nil`, this returns `allStudies`. Otherwise, a study is included when its recorded addition date is later than `lastBackupDate` or when its current content differs from the cached snapshot.
    /// - Parameters:
    ///   - allStudies: The complete list of available studies to evaluate.
    ///   - lastBackupDate: The date of the previous backup used as the cutoff; when `nil` all studies are selected.
    /// - Returns: An array of studies that need to be included in the incremental backup.
    public func studiesForIncrementalBackup(_ allStudies: [DicomStudy], since lastBackupDate: Date?) -> [DicomStudy] {
        guard let lastBackupDate else { return allStudies }

        var incrementalStudies: [DicomStudy] = []
        for study in allStudies {
            guard let studyDate = (lookupValue(forKey: "dateAdded", in: study) as? Date) ?? (lookupValue(forKey: "date", in: study) as? Date) else {
                incrementalStudies.append(study)
                continue
            }

            if studyDate > lastBackupDate {
                incrementalStudies.append(study)
            } else if studyNeedsBackup(study) {
                incrementalStudies.append(study)
            }
        }

        NSLog("[IncrementalBackup] Found %ld studies for incremental backup", incrementalStudies.count)
        return incrementalStudies
    }

    /// Selects studies that must be included in a differential backup.
    /// 
    /// Evaluates each study and includes it when any of the following is true:
    /// - The study's `dateAdded` is later than `fullBackupDate`.
    /// - The study has no entry in the last full backup snapshot.
    /// - The snapshot's stored hash for the study differs from the study's current hash.
    /// - Parameters:
    ///   - allStudies: The list of studies to evaluate.
    ///   - fullBackupDate: The date of the last full backup; if `nil`, the function returns `allStudies`.
    /// - Returns: An array of studies that differ from the last full snapshot or were added after `fullBackupDate`.
    public func studiesForDifferentialBackup(_ allStudies: [DicomStudy], sinceFullBackupDate fullBackupDate: Date?) -> [DicomStudy] {
        guard let fullBackupDate else { return allStudies }
        guard let snapshot = history.lastFullBackup?.snapshot else { return allStudies }

        var differential: [DicomStudy] = []
        for study in allStudies {
            let studyUID = studyIdentifier(for: study)
            let studyDate = (lookupValue(forKey: "dateAdded", in: study) as? Date) ?? Date.distantPast

            if studyDate > fullBackupDate {
                differential.append(study)
            } else if snapshot[studyUID] == nil {
                differential.append(study)
            } else if let storedHash = snapshot[studyUID]?.hash,
                      storedHash != studyHash(for: study) {
                differential.append(study)
            }
        }
        return differential
    }

    /// Records a backup snapshot for the provided studies and updates the persisted backup history.
    /// - Parameters:
    ///   - studies: The studies to include in the snapshot. Each study's UID, name, image count, and SHA-256 hash are recorded.
    ///   - type: The backup type; a `.full` backup replaces the last full record, other types update the last incremental record.
    ///   - date: The date associated with the snapshot entries and backup record. Defaults to the current date.
    public func recordBackupSnapshot(_ studies: [DicomStudy], type: OsiriXBackupType, date: Date = Date()) {
        var snapshot: [String: BackupSnapshotEntry] = [:]

        for study in studies {
            let hash = integrityValidator.sha256HashForStudy(study) ?? ""
            let studyUID = studyIdentifier(for: study, knownHash: hash, logMissing: true)
            let name = lookupValue(forKey: "name", in: study) as? String ?? ""
            let imageCount = UInt(imageCount(for: study))
            let entry = BackupSnapshotEntry(hash: hash, date: date, name: name, imageCount: imageCount)
            snapshot[studyUID] = entry
        }

        let record = BackupRecord(date: date, snapshot: snapshot, studyCount: UInt(studies.count))
        switch type {
        case .full:
            history.lastFullBackup = record
        case .incremental, .differential, .smart:
            if let existingRecord = history.lastIncrementalBackup {
                var mergedSnapshot = existingRecord.snapshot
                mergedSnapshot.merge(snapshot) { _, new in new }
                history.lastIncrementalBackup = BackupRecord(
                    date: date,
                    snapshot: mergedSnapshot,
                    studyCount: UInt(mergedSnapshot.count)
                )
            } else {
                history.lastIncrementalBackup = record
            }
        }
        persistHistory()
    }

    /// The date of the last recorded full backup.
    /// - Returns: The date of the last full backup, or `nil` if no full backup is recorded.
    public func lastFullBackupDate() -> Date? {
        history.lastFullBackup?.date
    }

    /// Retrieves the date of the last incremental backup.
    /// - Returns: The date of the last incremental backup, or `nil` if no incremental backup has been recorded.
    public func lastIncrementalBackupDate() -> Date? {
        history.lastIncrementalBackup?.date
    }

    /// Determines whether a study differs from the cached snapshot and therefore requires inclusion in a backup.
    /// - Returns: `true` if no cached snapshot exists for the study or its current hash differs from the stored hash, `false` otherwise.
    public func studyNeedsBackup(_ study: DicomStudy) -> Bool {
        let studyUID = studyIdentifier(for: study)
        guard let snapshot = mutableStudySnapshots[studyUID] as? NSDictionary,
              let lastHash = snapshot["hash"] as? String else { return true }
        let currentHash = integrityValidator.sha256HashForStudy(study)
        return currentHash != lastHash
    }

    /// Creates a JSON backup manifest file at the given filesystem path describing the provided studies.
    /// The manifest includes the backup date (ISO 8601), the current backup type, the total study count, and an array of per‑study manifest entries.
    /// - Parameters:
    ///   - filePath: Filesystem path where the manifest JSON will be written.
    ///   - studies: Array of studies to include in the manifest.
    /// - Throws: An error if JSON serialization fails or if writing the file to disk fails.
    public func createBackupManifest(at filePath: String, for studies: [DicomStudy]) throws {
        var manifest: [String: Any] = [:]
        manifest["backupDate"] = ISO8601DateFormatter().string(from: Date())
        manifest["backupType"] = currentBackupType.rawValue
        manifest["studyCount"] = studies.count

        let formatter = ISO8601DateFormatter()
        let studyManifests: [NSDictionary] = studies.compactMap {
            integrityValidator.generateStudyManifest($0).map { jsonSafeManifest($0, formatter: formatter) }
        }
        manifest["studies"] = studyManifests

        let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted])
        let url = URL(fileURLWithPath: filePath)
        try data.write(to: url, options: [.atomic])
    }

    /// Filters the provided studies to those that are missing from the snapshot or whose stored snapshot hash differs from the current study hash.
    /// - Parameters:
    ///   - currentStudies: The list of studies to evaluate.
    ///   - snapshot: A dictionary keyed by `studyInstanceUID` containing per-study snapshot dictionaries (each expected to include a `"hash"` string).
    /// - Returns: An array of studies that are either not present in `snapshot` or whose stored `"hash"` does not match the study's current hash.
    public func deltaStudies(_ currentStudies: [DicomStudy], from snapshot: NSDictionary) -> [DicomStudy] {
        let snapshotEntries = snapshot as? [String: NSDictionary] ?? [:]
        return currentStudies.filter { study in
            let studyUID = studyIdentifier(for: study)
            guard let entry = snapshotEntries[studyUID] else { return true }
            guard let storedHash = entry["hash"] as? String else { return true }
            return storedHash != studyHash(for: study)
        }
    }

    /// Computes the SHA-256 hash for a given study's contents.
    /// - Parameter study: The study whose hash will be computed.
    /// - Returns: A hex-encoded SHA-256 `String` for the study, or `nil` if a hash could not be produced.
    private func studyHash(for study: DicomStudy) -> String? {
        integrityValidator.sha256HashForStudy(study)
    }

    private func studyIdentifier(for study: DicomStudy, knownHash: String? = nil, logMissing: Bool = false) -> String {
        if let studyUID = lookupValue(forKey: "studyInstanceUID", in: study) as? String,
           !studyUID.isEmpty {
            return studyUID
        }

        let name = lookupValue(forKey: "name", in: study) as? String ?? ""
        let studyDate = lookupValue(forKey: "date", in: study) as? Date
        let dateAdded = lookupValue(forKey: "dateAdded", in: study) as? Date
        let imageCount = imageCount(for: study)
        let seriesIDs = (lookupValue(forKey: "series", in: study) as? [Any])?
            .compactMap { element -> String? in
                let object = element as AnyObject
                return lookupValue(forKey: "seriesInstanceUID", in: object) as? String
            }
            .joined(separator: ",") ?? ""
        let hash = knownHash ?? studyHash(for: study) ?? ""
        let source = [
            name,
            studyDate.map { String($0.timeIntervalSince1970) } ?? "",
            dateAdded.map { String($0.timeIntervalSince1970) } ?? "",
            seriesIDs,
            String(imageCount),
            hash
        ].joined(separator: "|")
        let sourceData = Data(source.utf8)
        let digest = integrityValidator.sha256HashForData(sourceData) ??
            sourceData.map { String(format: "%02x", $0) }.joined()
        let fallback = "missing-uid-\(digest)"
        if logMissing {
            NSLog("[IncrementalBackup] Study missing StudyInstanceUID; using deterministic fallback %@", fallback)
        }
        return fallback
    }

    private func jsonSafeManifest(_ manifest: NSDictionary, formatter: ISO8601DateFormatter) -> NSDictionary {
        let safeManifest = NSMutableDictionary(dictionary: manifest)
        for key in ["createdDate", "studyDate"] {
            if let date = safeManifest[key] as? Date {
                safeManifest[key] = formatter.string(from: date)
            }
        }
        return safeManifest
    }

    /// Compute the total number of images contained in all series of a study.
    /// - Parameter study: The DicomStudy whose series will be inspected.
    /// - Returns: The total count of images across all series; returns `0` if the study contains no series.
    private func imageCount(for study: DicomStudy) -> Int {
        guard let series = lookupValue(forKey: "series", in: study) as? [Any] else { return 0 }
        return series.reduce(into: 0) { partialResult, element in
            guard let dicomSeries = element as? NSObject,
                  let images = lookupValue(forKey: "images", in: dicomSeries) as? [Any] else { return }
            partialResult += images.count
        }
    }

    /// Loads persisted backup history from `historyURL` into the manager's `history` property.
    /// - Description: If the history file does not exist, the method returns immediately. If present, it attempts to read and decode the file using legacy keyed-archiving (`NSKeyedUnarchiver`) first and falls back to `PropertyListDecoder` decoding of `BackupHistory`. After successful loading, it refreshes the in-memory snapshot cache. Errors encountered while reading or decoding are logged.
    private func loadBackupHistory() {
        guard fileManager.fileExists(atPath: historyURL.path) else { return }
        do {
            let data = try Data(contentsOf: historyURL)
            if let dictionary = try? NSKeyedUnarchiver.unarchiveTopLevelObjectWithData(data) as? NSDictionary {
                history = BackupHistory(dictionary: dictionary)
            } else {
                let decoder = PropertyListDecoder()
                history = try decoder.decode(BackupHistory.self, from: data)
            }
            updateHistoryCaches()
        } catch {
            NSLog("[IncrementalBackup] Failed to load history: %@", error.localizedDescription)
        }
    }

    /// Persists the in-memory `history` to disk and updates the in-memory `backupHistory` dictionary.
    /// 
    /// Updates `backupHistory` with `lastFullBackup` and `lastIncrementalBackup` entries derived from `history`,
    /// ensures the directory for `historyURL` exists, and writes an archived representation of `history` to `historyURL`.
    /// On failure the method logs an error but does not throw.
    private func persistHistory() {
        updateBackupHistoryCache()

        do {
            let directory = historyURL.deletingLastPathComponent()
            if !fileManager.fileExists(atPath: directory.path) {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
            }
            let dictionary = history.toDictionary()
            let data = try NSKeyedArchiver.archivedData(withRootObject: dictionary, requiringSecureCoding: false)
            try data.write(to: historyURL, options: [.atomic])
        } catch {
            NSLog("[IncrementalBackup] Failed to save history: %@", error.localizedDescription)
        }
    }

    /// Rebuilds the in-memory study snapshot cache from the current history's combined snapshots.
    /// 
    /// Clears `studySnapshots` and repopulates it with each snapshot entry's dictionary representation keyed by the study UID.
    private func updateHistoryCaches() {
        updateBackupHistoryCache()
        updateSnapshotCache()
    }

    private func updateBackupHistoryCache() {
        mutableBackupHistory.removeAllObjects()
        if let full = history.lastFullBackup?.toDictionary() {
            mutableBackupHistory["lastFullBackup"] = full
        }
        if let incremental = history.lastIncrementalBackup?.toDictionary() {
            mutableBackupHistory["lastIncrementalBackup"] = incremental
        }
    }

    private func updateSnapshotCache() {
        mutableStudySnapshots.removeAllObjects()
        for (uid, entry) in history.combinedSnapshots {
            mutableStudySnapshots[uid] = entry.toDictionary()
        }
    }

    /// Provides the directory URL used to store backup history and snapshots.
    /// - Returns: A URL pointing to an `OsiriXBackup` directory located in the user's Application Support directory on macOS; otherwise a URL to an `OsiriXBackup` directory inside the system temporary directory.
    static func applicationSupportDirectory() -> URL {
        #if os(macOS)
        if let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let directory = url.appendingPathComponent("OsiriXBackup", isDirectory: true)
            return directory
        }
        #endif
        return URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("OsiriXBackup", isDirectory: true)
    }
}
