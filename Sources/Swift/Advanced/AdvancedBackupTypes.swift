import Foundation

@objc public enum OsiriXBackupType: Int, Codable {
    case full = 0
    case incremental = 1
    case differential = 2
    case smart = 3
}

@objc public enum OsiriXCompressionType: Int, Codable {
    case none = 0
    case gzip = 1
    case zlib = 2
    case lzma = 3
    case jpeg2000Lossless = 4
    case jpeg2000Lossy = 5
}
