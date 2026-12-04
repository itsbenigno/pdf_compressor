import SwiftUI
import PDFCompressorCore

struct HelpGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Quick Guide", systemImage: "questionmark.circle.fill")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button("Close") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    guideSection(
                        icon: "doc.badge.plus",
                        color: .accentColor,
                        title: "1. Add up to 5 PDFs at a time",
                        body: "Two equivalent input modes:\n• Drag & Drop: drag 1 to 5 PDF files directly onto the window.\n• Open Files (⌘O): click \"Choose Files from Finder…\" or the toolbar button."
                    )

                    guideSection(
                        icon: "photo.on.rectangle.angled",
                        color: .green,
                        title: "2. Compresses images only — never text",
                        body: "The app inspects each PDF's internal structure and recompresses only embedded image streams. Selectable text, fonts, vector graphics, links, and bookmarks remain 100% untouched.\nText-only or already-optimized PDFs are left unchanged."
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        Label("3. Three quality-focused levels", systemImage: "slider.horizontal.3")
                            .font(.headline)
                            .foregroundStyle(.primary)

                        ForEach(CompressionLevel.allCases) { level in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: level.sfSymbol)
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 18)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(level.title) — \(level.qualityBadge)")
                                        .font(.subheadline.weight(.semibold))
                                    Text(level.tooltipText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    guideSection(
                        icon: "arrow.uturn.backward.circle",
                        color: .blue,
                        title: "4. Safe saving & Replace Original with Undo",
                        body: "• Default mode: saves a separate \"_compressed.pdf\" copy next to each original (or in a custom folder) without touching the original.\n• Replace original: enable the checkbox in the bottom bar (or File → Replace Original Files) to overwrite files in place. An Undo button appears on each replaced file so you can instantly restore the original.\n• Removing a file with × (or clearing the list / quitting) permanently deletes its temporary backup and disables Undo."
                    )

                    Text("Tip: hover your mouse over any button, option, or level card to see a contextual tooltip.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                .padding(20)
            }
        }
        .frame(width: 470, height: 530)
    }

    private func guideSection(icon: String, color: Color, title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(color)
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .font(.headline)
            }
            Text(body)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
