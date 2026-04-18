import Foundation
#if canImport(Compression)
import Compression
#endif

public enum OsiriXCompressionError: Error, LocalizedError {
    case unsupportedType(OsiriXCompressionType)
    case compressionUnavailable
    case streamInitFailed
    case streamProcessingFailed
    case streamMadeNoProgress

    public var errorDescription: String? {
        switch self {
        case .unsupportedType(let type):
            return "Unsupported compression type: \(type.rawValue)"
        case .compressionUnavailable:
            return "Compression framework is unavailable."
        case .streamInitFailed:
            return "Compression stream initialization failed."
        case .streamProcessingFailed:
            return "Compression stream processing failed."
        case .streamMadeNoProgress:
            return "Compression stream made no progress."
        }
    }
}

@objcMembers
public final class OsiriXCompressionEngine: NSObject {
    public var preferredCompression: OsiriXCompressionType
    public var enableAdaptiveCompression: Bool
    public var compressionQuality: Double

    public override init() {
        self.preferredCompression = .zlib
        self.enableAdaptiveCompression = true
        self.compressionQuality = 0.8
        super.init()
    }

    /// Compresses the supplied data using the specified compression type.
    /// - Parameters:
    ///   - data: The input bytes to compress.
    ///   - type: The compression algorithm to apply.
    /// - Returns: Compressed data using the requested algorithm; returns the original `data` unchanged if the input is empty or `type` is `.none`.
    /// - Throws: `OsiriXCompressionError` when the type is unsupported or stream processing fails.
    public func compress(_ data: Data, with type: OsiriXCompressionType) throws -> Data {
        guard !data.isEmpty else { return data }
        switch type {
        case .none:
            return data
        case .zlib:
            return try performCompression(data, operation: COMPRESSION_STREAM_ENCODE, algorithm: COMPRESSION_ZLIB)
        case .lzma:
            return try performCompression(data, operation: COMPRESSION_STREAM_ENCODE, algorithm: COMPRESSION_LZMA)
        case .gzip, .jpeg2000Lossless, .jpeg2000Lossy:
            logUnsupported(type)
            throw OsiriXCompressionError.unsupportedType(type)
        }
    }

    /// Decompresses the given data using the specified compression type.
    /// - Parameters:
    ///   - data: The data to decompress.
    ///   - type: The compression type that was used on `data`.
    /// - Returns: `Data` containing the decompressed bytes for supported algorithms; returns the original `data` unchanged if it is empty or the type is `.none`.
    /// - Throws: `OsiriXCompressionError` when the type is unsupported or stream processing fails.
    public func decompress(_ data: Data, from type: OsiriXCompressionType) throws -> Data {
        guard !data.isEmpty else { return data }
        switch type {
        case .none:
            return data
        case .zlib:
            return try performCompression(data, operation: COMPRESSION_STREAM_DECODE, algorithm: COMPRESSION_ZLIB)
        case .lzma:
            return try performCompression(data, operation: COMPRESSION_STREAM_DECODE, algorithm: COMPRESSION_LZMA)
        case .gzip, .jpeg2000Lossless, .jpeg2000Lossy:
            logUnsupported(type)
            throw OsiriXCompressionError.unsupportedType(type)
        }
    }

    public func decompress(_ data: Data, with type: OsiriXCompressionType) throws -> Data {
        try decompress(data, from: type)
    }

    /// Selects the compression type appropriate for the given imaging modality, respecting the engine's adaptive setting.
    /// - Parameter modality: Imaging modality identifier (case-insensitive), e.g. "CT", "MR", "US", or "XA".
    /// - Returns: The chosen `OsiriXCompressionType`: `.lzma` for "CT" or "MR", `.none` for "US" or "XA", and `.zlib` for all other modalities. If adaptive compression is disabled, returns the configured `preferredCompression`.
    public func optimalCompression(for modality: String) -> OsiriXCompressionType {
        guard enableAdaptiveCompression else { return preferredCompression }
        switch modality.uppercased() {
        case "CT", "MR":
            return .lzma
        case "US", "XA":
            return .none
        default:
            return .zlib
        }
    }

    /// Estimates the compression ratio for the start of a data buffer using the specified compression type.
    /// - Parameters:
    ///   - data: The data to sample; at most the first 10,240 bytes are used.
    ///   - type: The compression algorithm to apply to the sample.
    /// - Returns: The ratio `compressedSize / sampleSize`; returns `1.0` when `type` is `.none`, `data` is empty, or compression produces no output.
    public func estimateCompressionRatio(for data: Data, type: OsiriXCompressionType) -> Double {
        guard type != .none, !data.isEmpty else { return 1.0 }
        let sampleSize = min(data.count, 10_240)
        let sample = data.prefix(sampleSize)
        guard let compressed = try? compress(Data(sample), with: type) else { return 1.0 }
        return compressed.isEmpty ? 1.0 : Double(compressed.count) / Double(sample.count)
    }

    /// Determines whether a file at the given path is a candidate for compression based on size and extension.
    ///
    /// The function returns `false` if the file's attributes cannot be read or its size is less than 1,024 bytes. Files with extensions commonly already compressed are also excluded.
    /// - Parameter filePath: The filesystem path of the file to evaluate.
    /// - Returns: `true` if the file exists, is at least 1,024 bytes, and its extension is not one of the known already-compressed types; `false` otherwise.
    public func shouldCompressFile(at filePath: String) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: filePath),
              let fileSize = attributes[.size] as? NSNumber else { return false }
        if fileSize.uintValue < 1_024 { return false }

        let fileName = URL(fileURLWithPath: filePath).lastPathComponent.lowercased()
        let compoundCompressedSuffixes = [".tar.gz", ".tar.bz2", ".tar.xz", ".tgz", ".tbz2", ".txz"]
        if compoundCompressedSuffixes.contains(where: { fileName.hasSuffix($0) }) {
            return false
        }

        let extensionLowercased = URL(fileURLWithPath: filePath).pathExtension.lowercased()
        let alreadyCompressed: Set<String> = [
            "jpg", "jpeg", "jp2", "zip", "gz", "png", "mp4", "dcm", "bz2", "7z", "rar", "tgz", "tar", "xz"
        ]
        return !alreadyCompressed.contains(extensionLowercased)
    }

    /// Returns a dictionary summarizing the engine's current compression configuration.
    /// 
    /// The dictionary includes the following keys:
    /// - `preferredType`: `String` — the raw value of `preferredCompression`.
    /// - `adaptiveEnabled`: `Bool` — whether adaptive compression is enabled.
    /// - `quality`: `Double` — the configured compression quality.
    /// - Returns: An `NSDictionary` containing the three keys described above.
    public func compressionStatistics() -> NSDictionary {
        return [
            "preferredType": String(preferredCompression.rawValue),
            "adaptiveEnabled": enableAdaptiveCompression,
            "quality": compressionQuality
        ]
    }

    /// Log that a requested compression type is unsupported.
    /// - Parameter type: The compression type to report; its `rawValue` is included in the log message.
    private func logUnsupported(_ type: OsiriXCompressionType) {
        NSLog("[CompressionEngine] Unsupported compression type requested: %ld", type.rawValue)
    }

    /// Processes the given data with a Compression stream using the specified operation and algorithm.
    /// - Parameters:
    ///   - data: The input bytes to compress or decompress.
    ///   - operation: The stream operation indicating encode (compress) or decode (decompress).
    ///   - algorithm: The compression algorithm to apply (for example, zlib or lzma).
    /// - Returns: The resulting compressed or decompressed `Data`.
    /// - Throws: `OsiriXCompressionError` when initialization or processing fails, or the Compression module is unavailable.
    private func performCompression(
        _ data: Data,
        operation: compression_stream_operation,
        algorithm: compression_algorithm
    ) throws -> Data {
        #if canImport(Compression)
        let placeholder = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { placeholder.deallocate() }

        var stream = compression_stream(
            dst_ptr: placeholder,
            dst_size: 0,
            src_ptr: UnsafePointer(placeholder),
            src_size: 0,
            state: nil
        )
        var status = compression_stream_init(&stream, operation, algorithm)
        guard status != COMPRESSION_STATUS_ERROR else { throw OsiriXCompressionError.streamInitFailed }
        defer { compression_stream_destroy(&stream) }

        let bufferSize = 64 * 1024
        let destinationBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { destinationBuffer.deallocate() }

        var output = Data()
        return try data.withUnsafeBytes { rawBuffer in
            guard let srcPointer = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                throw OsiriXCompressionError.streamProcessingFailed
            }
            stream.src_ptr = srcPointer
            stream.src_size = data.count
            stream.dst_ptr = destinationBuffer
            stream.dst_size = bufferSize

            let flags = operation == COMPRESSION_STREAM_ENCODE ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0

            repeat {
                let sourceSizeBefore = stream.src_size
                let destinationSizeBefore = stream.dst_size
                status = compression_stream_process(&stream, flags)
                let outputSize = bufferSize - stream.dst_size

                switch status {
                case COMPRESSION_STATUS_OK, COMPRESSION_STATUS_END:
                    if outputSize > 0 {
                        output.append(destinationBuffer, count: outputSize)
                        stream.dst_ptr = destinationBuffer
                        stream.dst_size = bufferSize
                    }
                    if status == COMPRESSION_STATUS_OK &&
                        outputSize == 0 &&
                        stream.src_size == sourceSizeBefore &&
                        stream.dst_size == destinationSizeBefore {
                        throw OsiriXCompressionError.streamMadeNoProgress
                    }
                case COMPRESSION_STATUS_ERROR:
                    throw OsiriXCompressionError.streamProcessingFailed
                default:
                    throw OsiriXCompressionError.streamProcessingFailed
                }
            } while status == COMPRESSION_STATUS_OK
            return output
        }
        #else
        throw OsiriXCompressionError.compressionUnavailable
        #endif
    }
}
