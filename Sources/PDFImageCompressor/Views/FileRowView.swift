import SwiftUI
import AppKit

struct FileRowView: View {
    let item: PDFFileItem
    let isGlobalCompressing: Bool
    let onUndo: () -> Void
    let onRemove: () -> Void

    private var isCompressingRow: Bool {
        if case .compressing = item.state { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                // Document / status icon with native macOS symbol animation
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(iconBackground)
                        .frame(width: 38, height: 38)
                    Image(systemName: iconName)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(iconColor)
                        .symbolEffect(.pulse, options: .repeating, isActive: isCompressingRow)
                        .symbolEffect(.bounce, value: isCompletedState)
                }

                // Main file info
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.fileName)
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if item.pageCount > 0 {
                            Text("\(item.pageCount) \(item.pageCount == 1 ? "pg." : "pgs.")")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(.quaternary.opacity(0.6), in: Capsule())
                        }
                    }

                    statusSubtitle
                }

                Spacer(minLength: 8)

                // Right side: metrics & actions
                trailingControls
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            // Smooth indeterminate progress bar along the bottom edge while compressing
            if isCompressingRow {
                ProgressView()
                    .progressViewStyle(.linear)
                    .controlSize(.mini)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isCompressingRow ? Color.accentColor.opacity(0.06) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isCompressingRow ? Color.accentColor.opacity(0.55) : Color(nsColor: .separatorColor).opacity(0.6),
                    lineWidth: isCompressingRow ? 1.25 : 0.75
                )
        )
        .animation(.spring(response: 0.3, dampingFraction: 0.82), value: item.state)
    }

    private var isCompletedState: Bool {
        if case .completed = item.state { return true }
        return false
    }

    private var iconName: String {
        switch item.state {
        case .ready: return "doc.richtext"
        case .compressing: return "arrow.down.right.and.arrow.up.left"
        case .completed: return "checkmark.circle.fill"
        case .restored: return "arrow.uturn.backward.circle.fill"
        case .skipped: return "doc.text"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private var iconColor: Color {
        switch item.state {
        case .ready, .compressing: return .accentColor
        case .completed: return .green
        case .restored: return .orange
        case .skipped: return .secondary
        case .failed: return .red
        }
    }

    private var iconBackground: Color {
        switch item.state {
        case .ready, .compressing: return Color.accentColor.opacity(0.12)
        case .completed: return Color.green.opacity(0.12)
        case .restored: return Color.orange.opacity(0.14)
        case .skipped: return Color.secondary.opacity(0.12)
        case .failed: return Color.red.opacity(0.12)
        }
    }

    @ViewBuilder
    private var statusSubtitle: some View {
        switch item.state {
        case .ready:
            HStack(spacing: 6) {
                Text(PDFFileItem.formatBytes(item.originalBytes))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if item.hasText {
                    Text("· Contains text (will be preserved)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        case .compressing:
            Text("Analyzing and compressing embedded images…")
                .font(.caption)
                .foregroundStyle(Color.accentColor)
        case .completed(_, _, _, let compressedBytes, _, let note):
            VStack(alignment: .leading, spacing: 2) {
                Text("\(PDFFileItem.formatBytes(item.originalBytes)) → \(PDFFileItem.formatBytes(compressedBytes))")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        case .restored:
            VStack(alignment: .leading, spacing: 2) {
                Text("\(PDFFileItem.formatBytes(item.originalBytes)) · Original restored")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
                Text("The original uncompressed PDF has been restored.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        case .skipped(let note):
            VStack(alignment: .leading, spacing: 2) {
                Text("\(PDFFileItem.formatBytes(item.originalBytes)) · Unchanged")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        case .failed(let message):
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }

    @ViewBuilder
    private var trailingControls: some View {
        HStack(spacing: 6) {
            switch item.state {
            case .ready, .restored:
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(isGlobalCompressing)
                .help("Remove this file from the list")

            case .compressing:
                ProgressView()
                    .controlSize(.small)

            case .completed(let outputURL, let backupURL, _, _, let savingsPercent, _):
                Text(String(format: "-%.0f%%", savingsPercent))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.14), in: Capsule())
                    .help("Size reduction achieved by compressing embedded images only")

                if backupURL != nil {
                    Button(action: onUndo) {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isGlobalCompressing)
                    .help("Restore the original uncompressed file. Closing this file with × permanently removes the Undo option.")
                }

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([outputURL])
                } label: {
                    Image(systemName: "magnifyingglass.circle")
                        .font(.system(size: 16))
                }
                .buttonStyle(.plain)
                .help("Reveal the compressed file in Finder")

                Button {
                    NSWorkspace.shared.open(outputURL)
                } label: {
                    Image(systemName: "eye.circle")
                        .font(.system(size: 16))
                }
                .buttonStyle(.plain)
                .help("Open the compressed PDF in Preview to inspect quality")

                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(isGlobalCompressing)
                .help(backupURL != nil
                      ? "Remove from list and permanently discard the Undo backup"
                      : "Remove from list (the compressed file stays saved on disk)")

            case .skipped, .failed:
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(isGlobalCompressing)
                .help("Remove from list")
            }
        }
    }
}
