# PDF Image Compressor

A native, open-source macOS application for compressing **only the embedded images** inside PDF documents while preserving 100% of selectable text, fonts, vector graphics, links, and bookmarks.

Built entirely with standard Apple frameworks (**SwiftUI**, **AppKit**, **PDFKit**, **CoreGraphics**, **ImageIO**, and **Compression**) with **zero third-party dependencies** and licensed under the **MIT License**.

---

## Features

- **Selective Image-Only Compression**: Parses the internal binary PDF structure (both classic `xref` tables and PDF 1.5+ `/Type /XRef` + `/ObjStm` streams) and recompresses only `/Subtype /Image` XObjects. Text-only or already-optimized PDFs are detected and left untouched.
- **3 Quality-Focused Compression Levels**:
  - **Light (Highest Quality)**: JPEG 80%, max long edge 2300 px (~200 DPI on A4) — nearly indistinguishable from the original.
  - **Balanced (Recommended)**: JPEG 72%, max long edge 1950 px (~165 DPI on A4) — great balance between quality and file size.
  - **Compact (Good Quality)**: JPEG 62%, max long edge 1600 px (~135 DPI on A4) — smaller files while keeping scanned text readable.
- **Two Input Modes (up to 5 PDFs at a time)**:
  - **Drag & Drop** directly onto the app window.
  - **Open Files (`⌘O`)** via the native macOS Finder dialog.
- **Safe Output + Replace Original with Undo**:
  - **Default**: saves `<filename>_compressed.pdf` next to the original (or in a chosen folder) without modifying the original.
  - **Replace original**: optional in-place replacement with a per-file **Undo** button backed by a temporary copy. Closing a file with `×`, clearing the list, or quitting the app permanently discards its temporary backup.
- **Automatic Integrity Verification**: Before writing to disk, every output PDF is verified with Apple's `PDFKit` to confirm it opens cleanly with the exact same page count and selectable text character count.
- **Native macOS Experience**: Unified toolbar, keyboard shortcuts (`⌘O`, `⌘R`, `⌘?`), subtle compression progress animations, hover tooltips on every control, and a built-in Quick Guide (`?`).
- **100% Local & Private**: All processing runs locally on your Mac with no network access and no analytics.

---

## Requirements

- **macOS 14.0 (Sonoma)** or later
- **Xcode Command Line Tools** (`xcode-select --install`) or Xcode

---

## Install from DMG (Recommended for Users)

1. Download `PDF-Image-Compressor.dmg` from the [GitHub Releases](../../releases) page.
2. Double-click the `.dmg` file to mount it.
3. Drag **PDF Image Compressor.app** into the **Applications** folder shortcut.

> **Note:** Because the app is self-built and not notarized with an Apple Developer ID certificate, macOS Gatekeeper may ask you to right-click the app and choose **Open** on the first launch (or allow it in **System Settings → Privacy & Security**).

---

## Build from Source

Clone the repository and build the standalone `.app` bundle:

```bash
git clone https://github.com/<your-username>/pdf_compressor.git
cd pdf_compressor
chmod +x scripts/build_app.sh scripts/build_dmg.sh
./scripts/build_app.sh
open "dist/PDF Image Compressor.app"
```

### Build a Distributable `.dmg` Installer

To package `dist/PDF-Image-Compressor.dmg` (with the standard drag-to-Applications layout):

```bash
./scripts/build_dmg.sh
# Or rebuild the app binary first, then package the DMG:
./scripts/build_dmg.sh --rebuild
```

> Build artifacts in `dist/` (`.app` and `.dmg`) are ignored by `.gitignore` so the Git repository stays clean and lightweight. Upload `dist/PDF-Image-Compressor.dmg` to **GitHub Releases** when publishing a new version.

### Running Unit Tests (with Xcode installed)

```bash
swift test
```

---

## Project Structure

```text
.
├── LICENSE                                  # MIT License
├── Package.swift                            # Swift Package manifest (macOS 14+, zero external deps)
├── README.md                                # Documentation
├── scripts/
│   ├── build_app.sh                         # Compiles Release binary & packages .app bundle
│   ├── build_dmg.sh                         # Packages drag-to-Applications .dmg installer
│   └── generate_icon.swift                  # Generates native AppIcon.icns via CoreGraphics/ImageIO
├── Sources/
│   ├── PDFCompressorCore/                   # Reusable pure-Swift PDF image compression engine
│   │   ├── CompressionLevel.swift           # Quality-focused presets (Light, Balanced, Compact)
│   │   ├── CompressionResult.swift          # Result metrics & typed errors
│   │   ├── PDFBinaryParser.swift            # Classic xref + PDF 1.5+ XRef stream & ObjStm parser
│   │   ├── PDFBinaryWriter.swift            # Clean PDF serializer with rebuilt xref table
│   │   ├── PDFImageCompressor.swift         # Image-only recompressor, verification & Undo backup manager
│   │   └── ZlibHelper.swift                 # Native Apple Compression framework zlib/predictor decoder
│   └── PDFImageCompressor/                  # Native macOS SwiftUI + AppKit application
│       ├── PDFImageCompressorApp.swift      # Entry point, menu commands, app exit backup cleanup
│       ├── Models/
│       │   ├── CompressorViewModel.swift    # Batch state (max 5 files), Replace Original & Undo logic
│       │   └── PDFFileItem.swift            # Per-file metadata & processing state
│       └── Views/
│           ├── ContentView.swift            # Main window, toolbar, footer & global drop target
│           ├── CompressionLevelPicker.swift # 3-level quality selector with hover tooltips
│           ├── DropZoneView.swift           # Drag & drop target + Finder picker button
│           ├── FileRowView.swift            # Animated row, savings pill, Undo, Finder & Preview actions
│           └── HelpGuideView.swift          # Built-in Quick Guide popover (?)
└── Tests/
    └── PDFCompressorCoreTests/
        └── CompressionEngineTests.swift     # Unit tests for text-only, mixed PDFs, and Replace + Undo
```

---

## How It Works

Unlike naive PDF compressors that rasterize entire pages into bitmaps (destroying selectable text and vector sharpness), **PDF Image Compressor** works directly at the PDF object level:

1. Parses the PDF cross-reference table/streams and object streams to index every indirect object.
2. Keeps all non-image objects (text streams, fonts, vector paths, links, bookmarks, metadata) byte-for-byte intact.
3. Inspects `/Subtype /Image` streams, skipping 1-bit masks, stencil masks, tiny icons, and small lossless graphics.
4. Decodes qualifying images with Apple's `ImageIO` / `Compression`, gently downscales only if exceeding the level's long-edge threshold (never resizing images that have an `/SMask` alpha channel), and re-encodes as high-quality JPEG.
5. Replaces an image stream **only** if the compressed version is meaningfully smaller; otherwise keeps the original stream untouched.
6. Rewrites a standards-compliant cross-reference table and verifies the output with `PDFKit` before saving.

---

## License

Copyright (c) 2026 Benigno Ansanelli.
Released under the [MIT License](LICENSE).
