import Foundation

public struct CompressionResult: Sendable {
    public let inputURL: URL
    public let outputURL: URL?
    public let backupURL: URL?
    public let replacedOriginal: Bool
    public let originalBytes: Int
    public let compressedBytes: Int
    public let pageCount: Int
    public let textCharacterCount: Int
    public let totalImagesFound: Int
    public let imagesCompressed: Int
    public let imagesSkipped: Int
    public let wasOptimized: Bool
    public let statusNote: String

    public var savedBytes: Int {
        max(0, originalBytes - compressedBytes)
    }

    public var savingsPercent: Double {
        guard originalBytes > 0, compressedBytes < originalBytes else { return 0 }
        return (Double(originalBytes - compressedBytes) / Double(originalBytes)) * 100.0
    }
}

public enum PDFCompressionError: LocalizedError, Sendable {
    case unreadableFile(String)
    case notAPDF
    case encryptedPDF
    case unsupportedStructure(String)
    case verificationFailed(String)
    case writeFailed(String)
    case undoFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let msg):
            return "Unable to read file: \(msg)"
        case .notAPDF:
            return "The selected file is not a valid PDF document."
        case .encryptedPDF:
            return "This PDF is password-protected or encrypted and cannot be compressed."
        case .unsupportedStructure(let msg):
            return "Unsupported PDF structure: \(msg)"
        case .verificationFailed(let msg):
            return "Integrity check failed (\(msg)). The original file was not modified."
        case .writeFailed(let msg):
            return "Unable to save the compressed file: \(msg)"
        case .undoFailed(let msg):
            return "Unable to restore the original file: \(msg)"
        }
    }
}
