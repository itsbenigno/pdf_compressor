// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PDFImageCompressor",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "PDFCompressorCore", targets: ["PDFCompressorCore"]),
        .executable(name: "PDFImageCompressor", targets: ["PDFImageCompressor"])
    ],
    targets: [
        .target(
            name: "PDFCompressorCore",
            path: "Sources/PDFCompressorCore",
            linkerSettings: [
                .linkedFramework("PDFKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ImageIO")
            ]
        ),
        .executableTarget(
            name: "PDFImageCompressor",
            dependencies: ["PDFCompressorCore"],
            path: "Sources/PDFImageCompressor",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("PDFKit"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "PDFCompressorCoreTests",
            dependencies: ["PDFCompressorCore"],
            path: "Tests/PDFCompressorCoreTests"
        )
    ]
)
