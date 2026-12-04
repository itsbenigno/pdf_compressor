import SwiftUI
import UniformTypeIdentifiers

struct DropZoneView: View {
    let isCompact: Bool
    let remainingSlots: Int
    let isTargeted: Bool
    let onOpenPicker: () -> Void

    var body: some View {
        VStack(spacing: isCompact ? 6 : 12) {
            if !isCompact {
                Image(systemName: isTargeted ? "arrow.down.doc.fill" : "doc.badge.plus")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary)
                    .symbolEffect(.bounce, value: isTargeted)
            }

            VStack(spacing: 4) {
                Text(isTargeted ? "Drop PDF files here" : "Drag & drop PDF files here")
                    .font(isCompact ? .subheadline.weight(.medium) : .title3.weight(.medium))
                    .foregroundStyle(.primary)

                Text(remainingSlots > 0
                     ? "Drop up to \(remainingSlots) more PDF \(remainingSlots == 1 ? "file" : "files") (maximum \(CompressorViewModel.maxFiles) at a time)"
                     : "Maximum limit of \(CompressorViewModel.maxFiles) files reached")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if remainingSlots > 0 {
                Button(action: onOpenPicker) {
                    Label("Choose Files from Finder…", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .controlSize(isCompact ? .small : .regular)
                .help("Open the macOS file picker (⌘O) to select up to \(CompressorViewModel.maxFiles) PDF files at once.")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, isCompact ? 14 : 32)
        .padding(.horizontal, 20)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isTargeted ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor).opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color(nsColor: .separatorColor),
                    style: StrokeStyle(lineWidth: isTargeted ? 2 : 1, dash: [6, 4])
                )
        )
        .animation(.easeInOut(duration: 0.15), value: isTargeted)
        .help("Drag & Drop mode: drop 1 to \(CompressorViewModel.maxFiles) PDF files here, or click the button to browse Finder.")
    }
}
