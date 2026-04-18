import Foundation
#if canImport(OsiriXAPI)
import OsiriXAPI
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(CommonCrypto)
import CommonCrypto
#endif

public protocol DicomImageAdapter {
    var completePath: String { get }
}

public protocol DicomSeriesAdapter {
    var images: [any DicomImageAdapter] { get }
}

public protocol DicomStudyAdapter {
    var series: [any DicomSeriesAdapter] { get }
}

@objcMembers
public final class OsiriXDeduplicationEngine: NSObject {
    public var enableBlockLevelDedup: Bool {
        get { stateQueue.sync { _enableBlockLevelDedup } }
        set { stateQueue.sync { _enableBlockLevelDedup = newValue } }
    }

    public var blockSize: UInt {
        get { stateQueue.sync { _blockSize } }
        set { stateQueue.sync { _blockSize = newValue } }
    }

    public var fingerprintDatabase: NSDictionary {
        stateQueue.sync { mutableFingerprintDatabase.copy() as? NSDictionary ?? [:] }
    }

    private static let fileHashChunkSize = 64 * 1024
    private static let memoryMappedHashThreshold: UInt64 = 10 * 1024 * 1024
    private static let backgroundQueue = DispatchQueue(label: "com.osirix.backup.deduplication.background", qos: .utility, attributes: .concurrent)

    private let fileManager: FileManager
    private let databaseURL: URL
    private let stateQueue = DispatchQueue(label: "com.osirix.backup.deduplication.state")
    private var mutableFingerprintDatabase: NSMutableDictionary
    private var _enableBlockLevelDedup: Bool
    private var _blockSize: UInt
    private var totalItemsProcessed: UInt = 0
    private var duplicateItemsDetected: UInt = 0

    public override convenience init() {
        let supportURL = OsiriXIncrementalBackupManager.applicationSupportDirectory()
        self.init(databaseURL: supportURL.appendingPathComponent("fingerprint_db.plist"))
    }

    public init(databaseURL: URL, fileManager: FileManager = .default) {
        self._enableBlockLevelDedup = true
        self._blockSize = 4_096
        self.fileManager = fileManager
        self.mutableFingerprintDatabase = NSMutableDictionary()
        self.databaseURL = databaseURL
        super.init()
        loadFingerprintDatabase()
    }

    deinit {
        saveFingerprintDatabase()
    }

    /// Compute a lowercase hex-encoded SHA-256 fingerprint for the given data.
    /// - Parameter data: The input bytes to fingerprint.
    /// - Returns: A lowercase hex string representing the SHA-256 digest of `data`.
    public func generateFingerprint(for data: Data) -> String {
        Self.sha256Hex(of: data)
    }

    /// Checks whether the file at the given path has a fingerprint already present in the engine's database. This synchronous API performs filesystem I/O before returning.
    /// - Returns: `true` if the file's computed fingerprint exists in the fingerprint database, `false` otherwise (also returns `false` if the file cannot be read).
    public func isDuplicate(_ filePath: String) -> Bool {
        guard let fingerprint = generateFingerprint(forFileAt: filePath) else { return false }
        return stateQueue.sync { mutableFingerprintDatabase[fingerprint] != nil }
    }

    /// Asynchronously checks whether a file has already been fingerprinted, offloading filesystem hashing work from the caller's executor.
    @nonobjc public func isDuplicateAsync(_ filePath: String) async -> Bool {
        await Self.runInBackground { self.isDuplicate(filePath) }
    }

    /// Filter the provided file paths to those detected as duplicates. This synchronous API performs filesystem I/O for each path.
    /// - Parameter filePaths: File-system paths of files to check for duplication.
    /// - Returns: An array containing only the input paths that are detected as duplicates.
    public func findDuplicates(_ filePaths: [String]) -> [String] {
        return filePaths.filter { isDuplicate($0) }
    }

    /// Asynchronously filters file paths to those detected as duplicates.
    @nonobjc public func findDuplicatesAsync(_ filePaths: [String]) async -> [String] {
        await Self.runInBackground { self.findDuplicates(filePaths) }
    }

    /// Scans a DicomStudy for image files, records fingerprints for new images, and counts duplicates found in this pass. This synchronous API performs filesystem I/O while hashing image files.
    /// 
    /// Traverses the study's `series` → `images` structure, reads each image's `completePath`, and updates the in-memory fingerprint database using path-based hashing. This method increments `totalItemsProcessed` for each image inspected and `duplicateItemsDetected` for each detected duplicate; new fingerprints are added to `fingerprintDatabase`.
    /// - Parameters:
    ///   - study: A `DicomStudy` object expected to contain a `series` array; each series is expected to contain an `images` array whose image objects expose a `completePath` string.
    /// - Returns: The number of duplicate images detected during this invocation.
    public func deduplicateStudy(_ study: DicomStudy) -> UInt {
        guard let adapter = makeAdapter(from: study) else { return 0 }
        return deduplicateStudy(adapter)
    }

    /// Scans a typed DICOM adapter graph for image files and updates the fingerprint database. This synchronous API performs filesystem I/O while hashing image files.
    /// - Parameter study: A typed adapter exposing series, images, and image file paths.
    /// - Returns: The number of duplicate images detected during this invocation.
    @nonobjc public func deduplicateStudy(_ study: any DicomStudyAdapter) -> UInt {
        var fingerprints: [(fingerprint: String, path: String)] = []
        var inspectedImageCount: UInt = 0

        for (seriesIndex, series) in study.series.enumerated() {
            for (imageIndex, image) in series.images.enumerated() {
                inspectedImageCount += 1
                let path = image.completePath.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !path.isEmpty else {
                    NSLog("[Deduplication] Skipping empty completePath at series %ld image %ld", seriesIndex, imageIndex)
                    continue
                }
                guard let fingerprint = generateFingerprint(forFileAt: path) else {
                    NSLog("[Deduplication] Skipping image at series %ld image %ld; failed to fingerprint (redacted path)", seriesIndex, imageIndex)
                    continue
                }

                fingerprints.append((fingerprint: fingerprint, path: path))
            }
        }

        guard inspectedImageCount > 0 else { return 0 }

        let deduplicated = stateQueue.sync { () -> UInt in
            var deduplicated: UInt = 0
            totalItemsProcessed += inspectedImageCount
            for item in fingerprints {
                if mutableFingerprintDatabase[item.fingerprint] != nil {
                    deduplicated += 1
                    duplicateItemsDetected += 1
                } else {
                    mutableFingerprintDatabase[item.fingerprint] = item.path
                }
            }
            if !fingerprints.isEmpty {
                saveFingerprintDatabaseLocked()
            }
            return deduplicated
        }
        return deduplicated
    }

    /// Asynchronously scans a DICOM study for duplicate image files.
    @nonobjc public func deduplicateStudyAsync(_ study: DicomStudy) async -> UInt {
        await Self.runInBackground { self.deduplicateStudy(study) }
    }

    /// Asynchronously scans a typed DICOM adapter graph for duplicate image files.
    @nonobjc public func deduplicateStudyAsync(_ study: any DicomStudyAdapter) async -> UInt {
        await Self.runInBackground { self.deduplicateStudy(study) }
    }

    public func generateFingerprint(forFileAt filePath: String) -> String? {
        let url = URL(fileURLWithPath: filePath)
        guard let attributes = try? fileManager.attributesOfItem(atPath: filePath),
              let size = attributes[.size] as? NSNumber else { return nil }

        if size.uint64Value > Self.memoryMappedHashThreshold,
           let mappedFingerprint = generateMemoryMappedFingerprint(for: url) {
            return mappedFingerprint
        }

        return generateStreamingFingerprint(for: url)
    }

    @discardableResult
    public func registerFingerprint(for url: URL) -> String? {
        guard let fingerprint = generateFingerprint(forFileAt: url.path) else { return nil }
        registerFingerprint(fingerprint: fingerprint, path: url.path)
        return fingerprint
    }

    /// Asynchronously registers a file fingerprint, offloading filesystem hashing and persistence from the caller's executor.
    @nonobjc public func registerFingerprintAsync(for url: URL) async -> String? {
        await Self.runInBackground { self.registerFingerprint(for: url) }
    }

    /// Asynchronously registers a file fingerprint by path.
    @nonobjc public func registerFingerprintAsync(for filePath: String) async -> String? {
        await registerFingerprintAsync(for: URL(fileURLWithPath: filePath))
    }

    public func registerFingerprint(fingerprint: String, path: String) {
        stateQueue.sync {
            mutableFingerprintDatabase[fingerprint] = path
            saveFingerprintDatabaseLocked()
        }
    }

    /// Computes the fraction of processed items that were detected as duplicates, clamped to the range 0.0–1.0.
    /// - Returns: The deduplication ratio (duplicateItemsDetected / totalItemsProcessed) clamped to 0.0–1.0; returns 0.0 when no items have been processed.
    public func calculateDeduplicationRatio() -> Double {
        stateQueue.sync {
            guard totalItemsProcessed > 0 else { return 0.0 }
            return min(max(Double(duplicateItemsDetected) / Double(totalItemsProcessed), 0.0), 1.0)
        }
    }

    /// Clears the in-memory fingerprint database, resets processing counters to zero, and reloads persisted fingerprints from disk.
    /// If the reload succeeds, logs the number of entries loaded.
    public func rebuildFingerprintDatabase() {
        let loadedCount = stateQueue.sync { () -> Int? in
            mutableFingerprintDatabase.removeAllObjects()
            totalItemsProcessed = 0
            duplicateItemsDetected = 0
            guard loadFingerprintDatabaseLocked() else { return nil }
            return mutableFingerprintDatabase.count
        }
        if let loadedCount {
            NSLog("[Deduplication] Rebuilt fingerprint database with %ld entries", loadedCount)
        }
    }

    /// Returns a snapshot of current deduplication metrics and configuration.
    /// - Returns: An `NSDictionary` with the following keys:
    ///   - `fingerprintCount`: the number of entries in the in-memory fingerprint database.
    ///   - `totalItemsProcessed`: the total number of items processed by the engine.
    ///   - `duplicateItemsDetected`: the total number of detected duplicate items.
    ///   - `deduplicationRatio`: a `Double` in the range 0.0–1.0 representing duplicates divided by processed items.
    ///   - `blockLevelEnabled`: a `Bool` indicating whether block-level deduplication is enabled.
    ///   - `blockSize`: the configured block size (unsigned integer).
    public func deduplicationStatistics() -> NSDictionary {
        return stateQueue.sync {
            let ratio: Double
            if totalItemsProcessed > 0 {
                ratio = min(max(Double(duplicateItemsDetected) / Double(totalItemsProcessed), 0.0), 1.0)
            } else {
                ratio = 0.0
            }
            return [
                "fingerprintCount": mutableFingerprintDatabase.count,
                "totalItemsProcessed": totalItemsProcessed,
                "duplicateItemsDetected": duplicateItemsDetected,
                "deduplicationRatio": ratio,
                "blockLevelEnabled": _enableBlockLevelDedup,
                "blockSize": _blockSize
            ]
        }
    }

    /// Persists the in-memory `fingerprintDatabase` to `databaseURL`.
    /// Ensures the database file's parent directory exists, writes a string-only property list atomically, and serializes the entire disk write through `stateQueue`. Failures are caught and logged; the method does not propagate errors.
    private func saveFingerprintDatabase() {
        stateQueue.sync {
            saveFingerprintDatabaseLocked()
        }
    }

    private func saveFingerprintDatabaseLocked() {
        do {
            let directory = databaseURL.deletingLastPathComponent()
            if !fileManager.fileExists(atPath: directory.path) {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
            }
            let snapshot = stringDictionary(from: mutableFingerprintDatabase)
            let data = try PropertyListSerialization.data(
                fromPropertyList: snapshot,
                format: .binary,
                options: 0
            )
            try data.write(to: databaseURL, options: [.atomic])
        } catch {
            NSLog("[Deduplication] Failed to save fingerprint database: %@", error.localizedDescription)
        }
    }

    /// Loads the persisted fingerprint database from disk into `fingerprintDatabase`.
    /// On success the in-memory database is replaced with the loaded contents.
    /// - Returns: `true` if the database file was found and successfully loaded, `false` if the file was missing or loading failed.
    @discardableResult
    private func loadFingerprintDatabase() -> Bool {
        stateQueue.sync {
            loadFingerprintDatabaseLocked()
        }
    }

    private func loadFingerprintDatabaseLocked() -> Bool {
        guard fileManager.fileExists(atPath: databaseURL.path) else { return false }
        do {
            let data = try Data(contentsOf: databaseURL)
            if let dictionary = try PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
            ) as? [String: String] {
                mutableFingerprintDatabase = NSMutableDictionary(dictionary: dictionary)
                return true
            }

            if let dictionary = try NSKeyedUnarchiver.unarchivedObject(
                ofClasses: [NSDictionary.self, NSMutableDictionary.self, NSString.self, NSMutableString.self],
                from: data
            ) as? NSDictionary {
                let stringOnlyDictionary = stringDictionary(from: dictionary)
                mutableFingerprintDatabase = NSMutableDictionary(dictionary: stringOnlyDictionary)
                return true
            }
        } catch {
            NSLog("[Deduplication] Failed to load fingerprint database: %@", error.localizedDescription)
        }
        return false
    }

    private func stringDictionary(from dictionary: NSDictionary) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in dictionary {
            guard let key = key as? String,
                  let value = value as? String else { continue }
            result[key] = value
        }
        return result
    }

    private func makeAdapter(from study: DicomStudy) -> (any DicomStudyAdapter)? {
        if let adapter = study as? any DicomStudyAdapter {
            return adapter
        }

        guard let seriesValues = collectionValues(forKey: "series", in: study) else {
            NSLog("[Deduplication] Unable to build DICOM adapter: study has no readable series collection")
            return nil
        }

        var seriesAdapters: [any DicomSeriesAdapter] = []
        for (seriesIndex, seriesValue) in seriesValues.enumerated() {
            if let adapter = seriesValue as? any DicomSeriesAdapter {
                seriesAdapters.append(adapter)
                continue
            }

            guard let imageValues = collectionValues(forKey: "images", in: seriesValue) else {
                NSLog("[Deduplication] Unable to build DICOM adapter: series %ld has no readable images collection", seriesIndex)
                return nil
            }

            var imageAdapters: [any DicomImageAdapter] = []
            for (imageIndex, imageValue) in imageValues.enumerated() {
                if let adapter = imageValue as? any DicomImageAdapter {
                    imageAdapters.append(adapter)
                    continue
                }

                guard let path = lookupValue(forKey: "completePath", in: imageValue) as? String,
                      !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    NSLog("[Deduplication] Unable to build DICOM adapter: series %ld image %ld has no readable completePath", seriesIndex, imageIndex)
                    return nil
                }
                imageAdapters.append(ReflectedDicomImageAdapter(completePath: path))
            }

            seriesAdapters.append(ReflectedDicomSeriesAdapter(images: imageAdapters))
        }

        return ReflectedDicomStudyAdapter(series: seriesAdapters)
    }

    private func collectionValues(forKey key: String, in object: Any) -> [Any]? {
        guard let value = lookupValue(forKey: key, in: object) else { return nil }
        if let array = value as? [Any] {
            return array
        }
        if let nsArray = value as? NSArray {
            return nsArray.map { $0 }
        }
        if let set = value as? NSSet {
            return set.allObjects
        }
        if let orderedSet = value as? NSOrderedSet {
            return orderedSet.array
        }
        return nil
    }

    private func generateStreamingFingerprint(for url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var digest = SHA256HexDigest()
        while true {
            let chunk = handle.readData(ofLength: Self.fileHashChunkSize)
            if chunk.isEmpty { break }
            digest.update(chunk)
        }
        return digest.finalize()
    }

    private func generateMemoryMappedFingerprint(for url: URL) -> String? {
        do {
            let mappedData = try Data(contentsOf: url, options: [.alwaysMapped])
            var digest = SHA256HexDigest()
            var offset = 0
            while offset < mappedData.count {
                let end = min(offset + Self.fileHashChunkSize, mappedData.count)
                digest.update(mappedData[offset..<end])
                offset = end
            }
            return digest.finalize()
        } catch {
            NSLog("[Deduplication] Failed to memory-map file for fingerprinting: %@", error.localizedDescription)
            return nil
        }
    }

    private static func sha256Hex(of data: Data) -> String {
        if let hash = OsiriXIntegrityValidator.sha256HashForData(data) {
            return hash
        }

        var digest = SHA256HexDigest()
        digest.update(data)
        return digest.finalize()
    }

    private static func runInBackground<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            backgroundQueue.async {
                continuation.resume(returning: work())
            }
        }
    }

    private static func hexString<S: Sequence>(for bytes: S) -> String where S.Element == UInt8 {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    private struct ReflectedDicomImageAdapter: DicomImageAdapter {
        let completePath: String
    }

    private struct ReflectedDicomSeriesAdapter: DicomSeriesAdapter {
        let images: [any DicomImageAdapter]
    }

    private struct ReflectedDicomStudyAdapter: DicomStudyAdapter {
        let series: [any DicomSeriesAdapter]
    }

    private struct SHA256HexDigest {
        #if canImport(CryptoKit)
        private var hasher = SHA256()

        mutating func update<D: DataProtocol>(_ data: D) {
            hasher.update(data: data)
        }

        mutating func finalize() -> String {
            OsiriXDeduplicationEngine.hexString(for: hasher.finalize())
        }
        #elseif canImport(CommonCrypto)
        private var context = CC_SHA256_CTX()

        init() {
            CC_SHA256_Init(&context)
        }

        mutating func update<D: DataProtocol>(_ data: D) {
            for region in data.regions {
                region.withUnsafeBytes { buffer in
                    guard let baseAddress = buffer.baseAddress else { return }
                    CC_SHA256_Update(&context, baseAddress, CC_LONG(buffer.count))
                }
            }
        }

        mutating func finalize() -> String {
            var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
            CC_SHA256_Final(&digest, &context)
            return OsiriXDeduplicationEngine.hexString(for: digest)
        }
        #else
        init() {
            NSLog("[Deduplication] No SHA-256 implementation available; cannot generate fingerprint.")
            fatalError("No SHA-256 implementation available for deduplication fingerprint generation.")
        }

        mutating func update<D: DataProtocol>(_ data: D) {}

        mutating func finalize() -> String {
            fatalError("No SHA-256 implementation available for deduplication fingerprint generation.")
        }
        #endif
    }
}
