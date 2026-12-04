import XCTest
import PDFKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import PDFCompressorCore

final class CompressionEngineTests: XCTestCase {

    func testTextOnlyPDFIsNotBloated() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pdfURL = tempDir.appendingPathComponent("text_only.pdf")
        try createTextOnlyPDF(at: pdfURL)

        let result = try PDFImageCompressor.compress(inputURL: pdfURL, level: .balanced)
        XCTAssertFalse(result.wasOptimized)
        XCTAssertEqual(result.totalImagesFound, 0)
        XCTAssertEqual(result.imagesCompressed, 0)
        XCTAssertGreaterThan(result.textCharacterCount, 10)
    }

    func testMixedPDFCompressesImageAndPreservesText() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pdfURL = tempDir.appendingPathComponent("mixed.pdf")
        try createMixedPDFWithHighQualityImage(at: pdfURL)

        let outURL = tempDir.appendingPathComponent("mixed_out.pdf")
        let result = try PDFImageCompressor.compress(inputURL: pdfURL, outputURL: outURL, level: .balanced)

        XCTAssertTrue(result.wasOptimized)
        XCTAssertFalse(result.replacedOriginal)
        XCTAssertNil(result.backupURL)
        XCTAssertGreaterThanOrEqual(result.imagesCompressed, 1)
        XCTAssertLessThan(result.compressedBytes, result.originalBytes)
        XCTAssertEqual(result.pageCount, 1)
        XCTAssertGreaterThan(result.textCharacterCount, 10)

        let outDoc = try XCTUnwrap(PDFDocument(url: outURL))
        XCTAssertEqual(outDoc.pageCount, 1)
        XCTAssertTrue(outDoc.page(at: 0)?.string?.contains("Sample mixed document") == true)
    }

    func testReplaceOriginalAndUndoRestoresExactBytes() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pdfURL = tempDir.appendingPathComponent("replaceable.pdf")
        try createMixedPDFWithHighQualityImage(at: pdfURL)
        let originalData = try Data(contentsOf: pdfURL)

        let result = try PDFImageCompressor.compress(
            inputURL: pdfURL,
            level: .balanced,
            replaceOriginal: true
        )
        XCTAssertTrue(result.wasOptimized)
        XCTAssertTrue(result.replacedOriginal)
        let backupURL = try XCTUnwrap(result.backupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))

        let replacedData = try Data(contentsOf: pdfURL)
        XCTAssertLessThan(replacedData.count, originalData.count)

        try PDFImageCompressor.restoreBackup(backupURL: backupURL, to: pdfURL)
        let restoredData = try Data(contentsOf: pdfURL)
        XCTAssertEqual(restoredData, originalData)
        XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))
    }

    // MARK: - Test PDF Builders

    private func createTextOnlyPDF(at url: URL) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let ctx = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
            XCTFail("Failed to create PDF context")
            return
        }
        ctx.beginPDFPage(nil)
        let text = "Sample text-only document to verify that no compression bloat occurs." as CFString
        let attr = [kCTFontAttributeName: CTFontCreateWithName("Helvetica" as CFString, 16, nil)] as CFDictionary
        let attrStr = CFAttributedStringCreate(nil, text, attr)!
        let line = CTLineCreateWithAttributedString(attrStr)
        ctx.textPosition = CGPoint(x: 50, y: 750)
        CTLineDraw(line, ctx)
        ctx.endPDFPage()
        ctx.closePDF()
    }

    private func createMixedPDFWithHighQualityImage(at url: URL) throws {
        let w = 1800, h = 1200
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        var seed: UInt64 = 42
        for y in 0..<h {
            for x in 0..<w {
                seed = seed &* 6364136223846793005 &+ 1
                let noise = UInt8((seed >> 33) & 0x1F)
                let idx = (y * w + x) * 4
                pixels[idx] = UInt8((x * 255 / w)) &+ noise
                pixels[idx + 1] = UInt8((y * 255 / h)) &+ noise
                pixels[idx + 2] = UInt8(((x + y) * 127 / (w + h))) &+ noise
                pixels[idx + 3] = 255
            }
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let imgCtx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        let cgImage = imgCtx.makeImage()!

        var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let ctx = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
            XCTFail("Failed to create PDF context")
            return
        }
        ctx.beginPDFPage(nil)
        ctx.draw(cgImage, in: CGRect(x: 40, y: 200, width: 515, height: 343))

        let text = "Sample mixed document: selectable text + high-resolution image." as CFString
        let attr = [kCTFontAttributeName: CTFontCreateWithName("Helvetica" as CFString, 14, nil)] as CFDictionary
        let attrStr = CFAttributedStringCreate(nil, text, attr)!
        let line = CTLineCreateWithAttributedString(attrStr)
        ctx.textPosition = CGPoint(x: 40, y: 760)
        CTLineDraw(line, ctx)

        ctx.endPDFPage()
        ctx.closePDF()
    }
}
