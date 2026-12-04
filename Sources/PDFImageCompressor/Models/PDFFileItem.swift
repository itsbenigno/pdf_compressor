import Foundation
import PDFKit
import PDFCompressorCore

enum FileProcessingState: Equatable {
    case ready
    case compressing
    case completed(
        outputURL: URL,
        backupURL: URL?,
        replacedOriginal: Bool,
        compressedBytes: Int,
        savingsPercent: Double,
        note: String
    )
    case restored
    case skipped(note: String)
    case failed(message: String)

    var backupURL: URL? {
        if case .completed(_, let backup, _, _, _, _) = self {
            return backup
        }
        return nil
    }
}

struct PDFFileItem: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let fileName: String
    let originalBytes: Int
    let pageCount: Int
    let hasText: Bool
    var state: FileProcessingState = .ready

    static func from(url: URL) -> PDFFileItem {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? Int) ?? 0
        var pages = 0
        var textFound = false
        if let doc = PDFDocument(url: url) {
            pages = doc.pageCount
            for i in 0..<min(doc.pageCount, 5) {
                if let s = doc.page(at: i)?.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    textFound = true
                    break
                }
            }
        }
        return PDFFileItem(
            url: url,
            fileName: url.lastPathComponent,
            originalBytes: size,
            pageCount: pages,
            hasText: textFound
        )
    }

    static func formatBytes(_ bytes: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }
}
