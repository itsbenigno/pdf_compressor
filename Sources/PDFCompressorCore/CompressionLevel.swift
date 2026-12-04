import Foundation

/// Quality-first compression presets.
/// Every level preserves selectable text, vectors, fonts, links, and metadata untouched.
public enum CompressionLevel: String, CaseIterable, Identifiable, Sendable {
    case light
    case balanced
    case compact

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .light: return "Light"
        case .balanced: return "Balanced"
        case .compact: return "Compact"
        }
    }

    public var qualityBadge: String {
        switch self {
        case .light: return "Highest Quality"
        case .balanced: return "Recommended"
        case .compact: return "Good Quality"
        }
    }

    public var shortDescription: String {
        switch self {
        case .light:
            return "Nearly indistinguishable from the original. Ideal for official documents and printing."
        case .balanced:
            return "Strong size reduction while keeping images crisp and scanned text very readable."
        case .compact:
            return "Smaller files for email and quick sharing while maintaining clear readability."
        }
    }

    public var tooltipText: String {
        switch self {
        case .light:
            return "JPEG quality 80%, max long edge 2300 px (~200 DPI on A4). Never alters text, vectors, or small logos."
        case .balanced:
            return "JPEG quality 72%, max long edge 1950 px (~165 DPI on A4). Great balance between quality and file size."
        case .compact:
            return "JPEG quality 62%, max long edge 1600 px (~135 DPI on A4). Stronger compression while keeping text readable."
        }
    }

    public var sfSymbol: String {
        switch self {
        case .light: return "sparkles"
        case .balanced: return "dial.medium"
        case .compact: return "arrow.down.right.and.arrow.up.left"
        }
    }

    /// JPEG quality in 0.0...1.0 passed to ImageIO.
    public var jpegQuality: CGFloat {
        switch self {
        case .light: return 0.80
        case .balanced: return 0.72
        case .compact: return 0.62
        }
    }

    /// Maximum allowed long edge (in pixels) before gentle high-quality downscaling.
    public var maxLongEdgePixels: Int {
        switch self {
        case .light: return 2300
        case .balanced: return 1950
        case .compact: return 1600
        }
    }

    /// Minimum existing compressed stream size (bytes) to even attempt recompression.
    public var minStreamBytes: Int {
        switch self {
        case .light: return 32_768
        case .balanced: return 20_480
        case .compact: return 12_288
        }
    }

    /// Minimum compressed stream size for lossless FlateDecode images before converting to JPEG.
    /// Higher threshold protects crisp vector-like logos and diagrams.
    public var minFlateBytes: Int {
        switch self {
        case .light: return 120_000
        case .balanced: return 60_000
        case .compact: return 30_000
        }
    }

    /// Minimum pixel dimension (width or height) for converting FlateDecode images to JPEG.
    public var minFlateDimension: Int {
        switch self {
        case .light: return 400
        case .balanced: return 250
        case .compact: return 200
        }
    }

    /// Minimum relative reduction (e.g. 0.05 = 5% smaller) required to replace an image stream.
    public var minSavingsRatio: Double {
        switch self {
        case .light: return 0.06
        case .balanced: return 0.05
        case .compact: return 0.04
        }
    }
}
