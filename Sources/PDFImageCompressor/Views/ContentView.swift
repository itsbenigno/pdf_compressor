import SwiftUI
import UniformTypeIdentifiers
import PDFCompressorCore

struct ContentView: View {
    @ObservedObject var viewModel: CompressorViewModel

    var body: some View {
        VStack(spacing: 0) {
            // Main content area
            VStack(spacing: 16) {
                // 3-level compression selector
                CompressionLevelPicker(
                    selectedLevel: $viewModel.selectedLevel,
                    hoveredLevel: $viewModel.hoveredLevel,
                    isDisabled: viewModel.isCompressing
                )

                // Notice banner (5-file limit, non-PDF ignored, undo restored, etc.)
                if let banner = viewModel.bannerMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(Color.accentColor)
                        Text(banner)
                            .font(.caption)
                            .foregroundStyle(.primary)
                        Spacer()
                        Button {
                            viewModel.bannerMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .help("Dismiss notice")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // Drop zone + File list
                if viewModel.items.isEmpty {
                    DropZoneView(
                        isCompact: false,
                        remainingSlots: viewModel.remainingSlots,
                        isTargeted: viewModel.isDropTargeted,
                        onOpenPicker: viewModel.openFilePicker
                    )
                    .frame(maxHeight: .infinity)
                } else {
                    VStack(spacing: 10) {
                        HStack {
                            Text("Selected Files (\(viewModel.items.count)/\(CompressorViewModel.maxFiles))")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if viewModel.remainingSlots > 0 && !viewModel.isCompressing {
                                Button {
                                    viewModel.openFilePicker()
                                } label: {
                                    Label("Add More…", systemImage: "plus")
                                        .font(.caption)
                                }
                                .buttonStyle(.link)
                                .help("Add more PDFs from Finder (\(viewModel.remainingSlots) \(viewModel.remainingSlots == 1 ? "slot" : "slots") remaining)")
                            }
                        }

                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(viewModel.items) { item in
                                    FileRowView(
                                        item: item,
                                        isGlobalCompressing: viewModel.isCompressing,
                                        onUndo: {
                                            viewModel.undoReplace(for: item)
                                        },
                                        onRemove: {
                                            viewModel.removeItem(item)
                                        }
                                    )
                                }
                            }
                        }
                        .frame(maxHeight: .infinity)

                        if viewModel.remainingSlots > 0 && !viewModel.isCompressing {
                            DropZoneView(
                                isCompact: true,
                                remainingSlots: viewModel.remainingSlots,
                                isTargeted: viewModel.isDropTargeted,
                                onOpenPicker: viewModel.openFilePicker
                            )
                        }
                    }
                }
            }
            .padding(20)

            Divider()

            // Native macOS bottom action bar
            footerBar
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)
        }
        .frame(minWidth: 600, idealWidth: 680, minHeight: 520, idealHeight: 600)
        .animation(.easeInOut(duration: 0.2), value: viewModel.bannerMessage)
        .onDrop(of: [.fileURL], isTargeted: $viewModel.isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    viewModel.openFilePicker()
                } label: {
                    Label("Open PDFs", systemImage: "folder.badge.plus")
                }
                .disabled(viewModel.remainingSlots == 0 || viewModel.isCompressing)
                .help("Open up to \(CompressorViewModel.maxFiles) PDF files from Finder (⌘O)")

                Button {
                    viewModel.clearAll()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .disabled(viewModel.items.isEmpty || viewModel.isCompressing)
                .help("Clear all files from the list and discard any Undo backups")

                Button {
                    viewModel.showHelpGuide.toggle()
                } label: {
                    Label("Help", systemImage: "questionmark.circle")
                }
                .help("Open the quick guide on compression levels, modes, and Undo")
                .popover(isPresented: $viewModel.showHelpGuide, arrowEdge: .bottom) {
                    HelpGuideView()
                }
            }
        }
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            // Output mode: Default (_compressed copy) vs Replace Original (with Undo)
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Replace original", isOn: $viewModel.replaceOriginal)
                    .toggleStyle(.checkbox)
                    .font(.caption.weight(.medium))
                    .disabled(viewModel.isCompressing)
                    .help("Overwrite each original PDF in place. An Undo button stays available for each file until you remove it with ×.")

                if viewModel.replaceOriginal {
                    Text("Original files will be replaced (Undo available until closed with ×)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "folder")
                            .foregroundStyle(.secondary)
                            .font(.caption2)

                        if let folder = viewModel.customOutputFolder {
                            Text("Save to: \(folder.lastPathComponent)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help("Compressed PDFs will be saved in: \(folder.path)")

                            Button {
                                viewModel.customOutputFolder = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Reset to saving next to each original file")
                        } else {
                            Text("Save next to original (_compressed.pdf)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .help("Default safe mode: saves a copy ending in _compressed.pdf without modifying the original.")
                        }

                        Button("Change…") {
                            viewModel.chooseOutputFolder()
                        }
                        .buttonStyle(.link)
                        .font(.caption2)
                        .disabled(viewModel.isCompressing)
                        .help("Choose a custom folder where all compressed PDFs will be saved")
                    }
                }
            }

            Spacer()

            // Animated progress or total savings badge
            if viewModel.isCompressing {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(Color.accentColor)
                        .symbolEffect(.pulse, options: .repeating, isActive: true)
                    Text("File \(viewModel.currentProcessingIndex) of \(viewModel.totalProcessingCount)…")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            } else if viewModel.totalSavedBytes > 0 {
                Text("Saved \(PDFFileItem.formatBytes(viewModel.totalSavedBytes))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
                    .help("Total disk space saved across compressed files in this session")
            }

            // Primary Compress button
            Button {
                viewModel.compressAll()
            } label: {
                if viewModel.isCompressing {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Compressing…")
                    }
                } else {
                    Label(
                        viewModel.completedCount > 0 ? "Recompress" : "Compress PDFs",
                        systemImage: "sparkles"
                    )
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!viewModel.canCompress)
            .keyboardShortcut("r", modifiers: .command)
            .help("Compress embedded images in all listed PDFs using the selected level (⌘R)")
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let validProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !validProviders.isEmpty else { return false }

        Task {
            var droppedURLs: [URL] = []
            for provider in validProviders {
                if let url = await loadFileURL(from: provider) {
                    droppedURLs.append(url)
                }
            }
            await MainActor.run {
                viewModel.addFiles(droppedURLs)
            }
        }
        return true
    }

    private func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else if let url = item as? URL {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
