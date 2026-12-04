import SwiftUI
import PDFCompressorCore

struct CompressionLevelPicker: View {
    @Binding var selectedLevel: CompressionLevel
    @Binding var hoveredLevel: CompressionLevel?
    let isDisabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Compression Level", systemImage: "slider.horizontal.3")
                .font(.headline)

            HStack(spacing: 10) {
                ForEach(CompressionLevel.allCases) { level in
                    LevelCard(
                        level: level,
                        isSelected: selectedLevel == level,
                        isHovered: hoveredLevel == level,
                        isDisabled: isDisabled,
                        onHoverChanged: { hovering in
                            if hovering {
                                hoveredLevel = level
                            } else if hoveredLevel == level {
                                hoveredLevel = nil
                            }
                        }
                    ) {
                        selectedLevel = level
                    }
                }
            }

            Text(selectedLevel.shortDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct LevelCard: View {
    let level: CompressionLevel
    let isSelected: Bool
    let isHovered: Bool
    let isDisabled: Bool
    let onHoverChanged: (Bool) -> Void
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: level.sfSymbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    Text(level.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }

                Text(level.qualityBadge)
                    .font(.caption2)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : (isHovered ? Color.primary.opacity(0.05) : Color(nsColor: .controlBackgroundColor)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor : Color(nsColor: .separatorColor),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover(perform: onHoverChanged)
        .help(level.tooltipText)
    }
}
