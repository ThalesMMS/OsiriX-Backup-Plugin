import Foundation

struct BackupSnapshotEntry: Codable {
    let hash: String
    let date: Date
    let name: String
    let imageCount: UInt

    init(hash: String, date: Date, name: String, imageCount: UInt) {
        self.hash = hash
        self.date = date
        self.name = name
        self.imageCount = imageCount
    }

    init?(dictionary: NSDictionary) {
        guard
            let hash = dictionary["hash"] as? String,
            let date = dictionary["date"] as? Date
        else { return nil }

        let name = dictionary["name"] as? String ?? ""
        let imageCountValue = dictionary["imageCount"] as? NSNumber
        self.init(hash: hash, date: date, name: name, imageCount: imageCountValue?.uintValue ?? 0)
    }

    /// Serializes the snapshot entry into an NSDictionary representation.
    /// - Returns: An NSDictionary with keys "hash", "date", "name", and "imageCount" (where "imageCount" is stored as an `NSNumber`).
    func toDictionary() -> NSDictionary {
        return [
            "hash": hash,
            "date": date,
            "name": name,
            "imageCount": NSNumber(value: imageCount)
        ]
    }
}

struct BackupRecord: Codable {
    let date: Date
    let snapshot: [String: BackupSnapshotEntry]
    let studyCount: UInt

    init(date: Date, snapshot: [String: BackupSnapshotEntry], studyCount: UInt) {
        self.date = date
        self.snapshot = snapshot
        self.studyCount = studyCount
    }

    init?(dictionary: NSDictionary) {
        guard
            let date = dictionary["date"] as? Date,
            let snapshotDictionary = dictionary["snapshot"] as? NSDictionary
        else { return nil }

        var snapshot: [String: BackupSnapshotEntry] = [:]
        for (key, value) in snapshotDictionary {
            guard let key = key as? String, let entryDict = value as? NSDictionary,
                  let entry = BackupSnapshotEntry(dictionary: entryDict) else { continue }
            snapshot[key] = entry
        }

        let countValue = dictionary["studyCount"] as? NSNumber
        self.init(date: date, snapshot: snapshot, studyCount: countValue?.uintValue ?? UInt(snapshot.count))
    }

    /// Converts the backup record into an `NSDictionary` suitable for storage or serialization.
    /// - Returns: An `NSDictionary` containing:
    ///   - `date`: the record's `Date`
    ///   - `snapshot`: an `NSDictionary` mapping each snapshot key to that entry's dictionary representation
    ///   - `studyCount`: an `NSNumber` representing the record's `studyCount`
    func toDictionary() -> NSDictionary {
        let snapshotDictionary = snapshot.reduce(into: NSMutableDictionary()) { $0[$1.key] = $1.value.toDictionary() }
        return [
            "date": date,
            "snapshot": snapshotDictionary,
            "studyCount": NSNumber(value: studyCount)
        ]
    }
}

struct BackupHistory: Codable {
    var lastFullBackup: BackupRecord?
    var lastIncrementalBackup: BackupRecord?

    init(lastFullBackup: BackupRecord? = nil, lastIncrementalBackup: BackupRecord? = nil) {
        self.lastFullBackup = lastFullBackup
        self.lastIncrementalBackup = lastIncrementalBackup
    }

    init(dictionary: NSDictionary) {
        if let fullDict = dictionary["lastFullBackup"] as? NSDictionary {
            self.lastFullBackup = BackupRecord(dictionary: fullDict)
        }
        if let incrementalDict = dictionary["lastIncrementalBackup"] as? NSDictionary {
            self.lastIncrementalBackup = BackupRecord(dictionary: incrementalDict)
        }
    }

    /// Converts the backup history into an NSDictionary containing the present backup records.
    /// - Note: Only includes the keys `"lastFullBackup"` and `"lastIncrementalBackup"` if the corresponding records exist; each value is the result of that record's `toDictionary()`.
    /// - Returns: An NSDictionary mapping `"lastFullBackup"` and/or `"lastIncrementalBackup"` to their dictionary representations.
    func toDictionary() -> NSDictionary {
        let dictionary = NSMutableDictionary()
        if let full = lastFullBackup {
            dictionary["lastFullBackup"] = full.toDictionary()
        }
        if let incremental = lastIncrementalBackup {
            dictionary["lastIncrementalBackup"] = incremental.toDictionary()
        }
        return dictionary
    }

    var combinedSnapshots: [String: BackupSnapshotEntry] {
        var all: [String: BackupSnapshotEntry] = [:]
        if let full = lastFullBackup {
            all.merge(full.snapshot) { $1 }
        }
        if let incremental = lastIncrementalBackup {
            all.merge(incremental.snapshot) { $1 }
        }
        return all
    }
}