import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import PDFCompressorCore

@MainActor
final class CompressorViewModel: ObservableObject {
    static let maxFiles = 5

    @Published var items: [PDFFileItem] = []
    @Published var selectedLevel: CompressionLevel = .balanced
    @Published var customOutputFolder: URL? = nil
    @Published var replaceOriginal: Bool = false
    @Published var isCompressing: Bool = false
    @Published var currentProcessingIndex: Int = 0
    @Published var totalProcessingCount: Int = 0
    @Published var bannerMessage: String? = nil
    @Published var showHelpGuide: Bool = false
    @Published var isDropTargeted: Bool = false
    @Published var hoveredLevel: CompressionLevel? = nil

    var remainingSlots: Int {
        max(0, Self.maxFiles - items.count)
    }

    var canCompress: Bool {
        !items.isEmpty && !isCompressing
    }

    var totalSavedBytes: Int {
        items.reduce(0) { acc, item in
            if case .completed(_, _, _, let compressedBytes, _, _) = item.state {
                return acc + max(0, item.originalBytes - compressedBytes)
            }
            return acc
        }
    }

    var completedCount: Int {
        items.filter {
            if case .completed = $0.state { return true }
            return false
        }.count
    }

    var compressionProgress: Double {
        guard totalProcessingCount > 0 else { return 0 }
        return Double(currentProcessingIndex) / Double(totalProcessingCount)
    }

    // MARK: - File Management

    func openFilePicker() {
        let panel = NSOpenPanel()
        panel.title = "Select up to \(Self.maxFiles) PDF files"
        panel.message = "Choose one or more PDF files containing images to compress (maximum \(Self.maxFiles) files at a time)."
        panel.prompt = "Add PDFs"
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        if panel.runModal() == .OK {
            addFiles(panel.urls)
        }
    }

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Output Folder"
        panel.message = "Compressed PDFs will be saved in this folder without modifying the originals."
        panel.prompt = "Select Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true

        if panel.runModal() == .OK, let folder = panel.url {
            customOutputFolder = folder
            replaceOriginal = false
        }
    }

    func addFiles(_ urls: [URL]) {
        bannerMessage = nil

        let pdfURLs = urls.filter { $0.pathExtension.lowercased() == "pdf" }
        let nonPDFCount = urls.count - pdfURLs.count

        let existingPaths = Set(items.map { $0.url.standardizedFileURL.path })
        let uniqueNew = pdfURLs.filter { !existingPaths.contains($0.standardizedFileURL.path) }

        if uniqueNew.isEmpty {
            if nonPDFCount > 0 {
                bannerMessage = "Only PDF files are supported."
            } else if !pdfURLs.isEmpty {
                bannerMessage = "The selected files are already in the list."
            }
            return
        }

        let slots = remainingSlots
        if slots == 0 {
            bannerMessage = "Maximum limit of \(Self.maxFiles) files reached. Remove a file or clear the list to add more."
            return
        }

        let accepted = Array(uniqueNew.prefix(slots))
        let newItems = accepted.map { PDFFileItem.from(url: $0) }
        items.append(contentsOf: newItems)

        if uniqueNew.count > slots {
            bannerMessage = "Maximum \(Self.maxFiles) files at a time: added the first \(accepted.count) \(accepted.count == 1 ? "file" : "files")."
        } else if nonPDFCount > 0 {
            bannerMessage = "Added \(accepted.count) PDF(s) (ignored \(nonPDFCount) non-PDF \(nonPDFCount == 1 ? "file" : "files"))."
        }
    }

    /// Removes a file from the list and permanently discards any temporary Undo backup for it.
    func removeItem(_ item: PDFFileItem) {
        PDFImageCompressor.discardBackup(at: item.state.backupURL)
        items.removeAll { $0.id == item.id }
        bannerMessage = nil
    }

    /// Clears all files from the list and permanently discards all temporary Undo backups.
    func clearAll() {
        guard !isCompressing else { return }
        for item in items {
            PDFImageCompressor.discardBackup(at: item.state.backupURL)
        }
        items.removeAll()
        bannerMessage = nil
    }

    /// Restores the original file from its temporary Undo backup.
    func undoReplace(for item: PDFFileItem) {
        guard !isCompressing, let backupURL = item.state.backupURL else { return }
        do {
            try PDFImageCompressor.restoreBackup(backupURL: backupURL, to: item.url)
            if let idx = items.firstIndex(where: { $0.id == item.id }) {
                items[idx].state = .restored
            }
            bannerMessage = "Restored original file: \(item.fileName)"
        } catch {
            bannerMessage = error.localizedDescription
        }
    }

    // MARK: - Compression Execution

    func compressAll() {
        guard canCompress else { return }
        isCompressing = true
        bannerMessage = nil

        let level = selectedLevel
        let outputFolder = customOutputFolder
        let shouldReplace = replaceOriginal
        let snapshot = items
        totalProcessingCount = snapshot.count
        currentProcessingIndex = 0

        Task {
            for (stepIdx, item) in snapshot.enumerated() {
                currentProcessingIndex = stepIdx + 1

                // If this file was previously replaced in-place and still has an Undo backup,
                // restore the true original first to avoid double-JPEG generation loss.
                let existingBackup = items.first(where: { $0.id == item.id })?.state.backupURL
                if let backup = existingBackup {
                    try? PDFImageCompressor.restoreBackup(backupURL: backup, to: item.url)
                }

                if let idx = items.firstIndex(where: { $0.id == item.id }) {
                    items[idx].state = .compressing
                }

                let targetURL: URL? = shouldReplace ? nil : outputFolder.map { folder in
                    let base = item.url.deletingPathExtension().lastPathComponent
                    var candidate = folder.appendingPathComponent("\(base)_compressed.pdf")
                    var counter = 2
                    while FileManager.default.fileExists(atPath: candidate.path) {
                        candidate = folder.appendingPathComponent("\(base)_compressed_\(counter).pdf")
                        counter += 1
                    }
                    return candidate
                }

                let resultState: FileProcessingState = await Task.detached(priority: .userInitiated) {
                    do {
                        let res = try PDFImageCompressor.compress(
                            inputURL: item.url,
                            outputURL: targetURL,
                            level: level,
                            replaceOriginal: shouldReplace
                        )
                        if res.wasOptimized, let outURL = res.outputURL {
                            return .completed(
                                outputURL: outURL,
                                backupURL: res.backupURL,
                                replacedOriginal: res.replacedOriginal,
                                compressedBytes: res.compressedBytes,
                                savingsPercent: res.savingsPercent,
                                note: res.statusNote
                            )
                        } else {
                            return .skipped(note: res.statusNote)
                        }
                    } catch {
                        return .failed(message: error.localizedDescription)
                    }
                }.value

                if let idx = items.firstIndex(where: { $0.id == item.id }) {
                    items[idx].state = resultState
                }
            }

            isCompressing = false
        }
    }
}
