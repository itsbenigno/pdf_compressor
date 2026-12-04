import Foundation
import CoreGraphics
import ImageIO
import PDFKit
import UniformTypeIdentifiers

public enum PDFImageCompressor {
    private static let backupDirectoryName = "PDFImageCompressorBackups"

    /// Compresses ONLY the embedded images inside a PDF while leaving text, vectors, fonts, links, and metadata untouched.
    /// - Parameters:
    ///   - inputURL: Source PDF file URL.
    ///   - outputURL: Optional explicit output file URL (ignored when `replaceOriginal` is `true`).
    ///   - level: Quality-oriented compression level.
    ///   - replaceOriginal: When `true`, creates a temporary backup for Undo and atomically replaces `inputURL`.
    public static func compress(
        inputURL: URL,
        outputURL: URL? = nil,
        level: CompressionLevel,
        replaceOriginal: Bool = false
    ) throws -> CompressionResult {
        let originalData: Data
        do {
            originalData = try Data(contentsOf: inputURL)
        } catch {
            throw PDFCompressionError.unreadableFile(error.localizedDescription)
        }

        let originalBytes = originalData.count

        // Baseline inspection via Apple's PDFKit (page count + text count for integrity verification)
        guard let originalPDF = PDFDocument(data: originalData) else {
            throw PDFCompressionError.notAPDF
        }
        if originalPDF.isEncrypted || originalPDF.isLocked {
            throw PDFCompressionError.encryptedPDF
        }

        let pageCount = originalPDF.pageCount
        let originalTextCount = countTextCharacters(in: originalPDF)

        // Parse binary PDF objects
        var parsedDoc = try PDFBinaryParser.parse(data: originalData)

        // Identify all /SMask target object numbers so we never alter soft-mask alpha channels
        var smaskTargets: Set<Int> = []
        for obj in parsedDoc.objects.values {
            if let dict = obj.dictionary, case .indirectRef(let refNum, _) = dict["SMask"] {
                smaskTargets.insert(refNum)
            }
        }

        var totalImagesFound = 0
        var imagesCompressed = 0
        var imagesSkipped = 0

        let objectNumbers = parsedDoc.objects.keys.sorted()
        for objNum in objectNumbers {
            guard var obj = parsedDoc.objects[objNum],
                  let dict = obj.dictionary,
                  let streamData = obj.streamData,
                  dict["Subtype"]?.nameValue == "Image" else {
                continue
            }

            totalImagesFound += 1

            // Never modify soft masks, stencil image masks, or explicit masks
            if smaskTargets.contains(objNum) ||
               dict["ImageMask"]?.boolValue == true ||
               dict["Mask"] != nil {
                imagesSkipped += 1
                continue
            }

            if let updated = tryRecompressImage(
                dict: dict,
                streamData: streamData,
                allObjects: parsedDoc.objects,
                level: level
            ) {
                obj.dictionary = updated.dictionary
                obj.streamData = updated.streamData
                obj.rawBody = PDFBinaryWriter.buildStreamBody(
                    dictionary: updated.dictionary,
                    streamData: updated.streamData
                )
                parsedDoc.objects[objNum] = obj
                imagesCompressed += 1
            } else {
                imagesSkipped += 1
            }
        }

        // If no images were improved, don't rewrite or bloat the file
        if imagesCompressed == 0 {
            let note: String
            if totalImagesFound == 0 {
                note = "Text/vectors only · No images to compress"
            } else {
                note = "Already optimized (\(totalImagesFound) \(totalImagesFound == 1 ? "image" : "images") checked, no worthwhile savings)"
            }
            return CompressionResult(
                inputURL: inputURL,
                outputURL: nil,
                backupURL: nil,
                replacedOriginal: false,
                originalBytes: originalBytes,
                compressedBytes: originalBytes,
                pageCount: pageCount,
                textCharacterCount: originalTextCount,
                totalImagesFound: totalImagesFound,
                imagesCompressed: 0,
                imagesSkipped: imagesSkipped,
                wasOptimized: false,
                statusNote: note
            )
        }

        // Serialize new PDF
        let outputData = PDFBinaryWriter.write(document: parsedDoc)

        // Ensure overall file actually got smaller
        if outputData.count >= originalBytes {
            return CompressionResult(
                inputURL: inputURL,
                outputURL: nil,
                backupURL: nil,
                replacedOriginal: false,
                originalBytes: originalBytes,
                compressedBytes: originalBytes,
                pageCount: pageCount,
                textCharacterCount: originalTextCount,
                totalImagesFound: totalImagesFound,
                imagesCompressed: 0,
                imagesSkipped: totalImagesFound,
                wasOptimized: false,
                statusNote: "Already optimal for this level"
            )
        }

        // Integrity verification with PDFKit before touching disk
        guard let verifiedPDF = PDFDocument(data: outputData) else {
            throw PDFCompressionError.verificationFailed("resulting PDF could not be opened")
        }
        guard verifiedPDF.pageCount == pageCount else {
            throw PDFCompressionError.verificationFailed("page count mismatch (\(verifiedPDF.pageCount) vs \(pageCount))")
        }
        let verifiedTextCount = countTextCharacters(in: verifiedPDF)
        guard verifiedTextCount == originalTextCount else {
            throw PDFCompressionError.verificationFailed("text content mismatch (\(verifiedTextCount) vs \(originalTextCount))")
        }

        // Write output (either non-destructive _compressed copy or atomic replace with Undo backup)
        let finalOutputURL: URL
        var backupURL: URL? = nil

        if replaceOriginal {
            let backup = try createBackup(of: originalData)
            do {
                try outputData.write(to: inputURL, options: .atomic)
                finalOutputURL = inputURL
                backupURL = backup
            } catch {
                discardBackup(at: backup)
                throw PDFCompressionError.writeFailed(error.localizedDescription)
            }
        } else {
            finalOutputURL = outputURL ?? defaultOutputURL(for: inputURL)
            do {
                try outputData.write(to: finalOutputURL, options: .atomic)
            } catch {
                throw PDFCompressionError.writeFailed(error.localizedDescription)
            }
        }

        var noteParts: [String] = []
        noteParts.append(imagesCompressed == 1 ? "1 image compressed" : "\(imagesCompressed) images compressed")
        if originalTextCount > 0 {
            noteParts.append("Text preserved")
        }
        if imagesSkipped > 0 {
            noteParts.append("\(imagesSkipped) unchanged")
        }
        if replaceOriginal {
            noteParts.append("Original replaced")
        }

        return CompressionResult(
            inputURL: inputURL,
            outputURL: finalOutputURL,
            backupURL: backupURL,
            replacedOriginal: replaceOriginal,
            originalBytes: originalBytes,
            compressedBytes: outputData.count,
            pageCount: pageCount,
            textCharacterCount: originalTextCount,
            totalImagesFound: totalImagesFound,
            imagesCompressed: imagesCompressed,
            imagesSkipped: imagesSkipped,
            wasOptimized: true,
            statusNote: noteParts.joined(separator: " · ")
        )
    }

    /// Restores the original PDF bytes from a temporary Undo backup and removes the backup file.
    public static func restoreBackup(backupURL: URL, to originalURL: URL) throws {
        do {
            let originalData = try Data(contentsOf: backupURL)
            try originalData.write(to: originalURL, options: .atomic)
            discardBackup(at: backupURL)
        } catch {
            throw PDFCompressionError.undoFailed(error.localizedDescription)
        }
    }

    /// Permanently deletes a temporary Undo backup file so Undo is no longer available.
    public static func discardBackup(at backupURL: URL?) {
        guard let backupURL else { return }
        try? FileManager.default.removeItem(at: backupURL)
    }

    /// Removes all temporary backups created by this app (e.g. on app termination).
    public static func purgeAllBackups() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(backupDirectoryName)
        try? FileManager.default.removeItem(at: dir)
    }

    /// Generates a non-destructive output URL next to the original file (never overwrites original).
    public static func defaultOutputURL(for inputURL: URL) -> URL {
        let dir = inputURL.deletingLastPathComponent()
        let baseName = inputURL.deletingPathExtension().lastPathComponent
        let fm = FileManager.default

        var candidate = dir.appendingPathComponent("\(baseName)_compressed.pdf")
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(baseName)_compressed_\(counter).pdf")
            counter += 1
        }
        return candidate
    }

    private static func createBackup(of data: Data) throws -> URL {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(backupDirectoryName)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let backupURL = dir.appendingPathComponent("\(UUID().uuidString).pdf")
        try data.write(to: backupURL, options: .atomic)
        return backupURL
    }

    // MARK: - Single Image Recompression

    private enum ImageColorKind {
        case rgb
        case gray
        case unsupported
    }

    private struct RecompressedImage {
        let dictionary: [String: PDFValue]
        let streamData: Data
    }

    private static func tryRecompressImage(
        dict: [String: PDFValue],
        streamData: Data,
        allObjects: [Int: PDFIndirectObject],
        level: CompressionLevel
    ) -> RecompressedImage? {
        guard let width = dict["Width"]?.intValue,
              let height = dict["Height"]?.intValue,
              width >= 64, height >= 64 else {
            return nil
        }

        let bpc = dict["BitsPerComponent"]?.intValue ?? 8
        // Skip 1-bit monochrome scans (CCITT/JBIG2) and 16-bit images
        guard bpc == 8 else { return nil }

        // Skip tiny image streams
        guard streamData.count >= level.minStreamBytes else { return nil }

        // Determine primary filter
        let filterName = primaryFilterName(from: dict["Filter"])
        let colorKind = resolveColorKind(dict["ColorSpace"], allObjects: allObjects)
        guard colorKind != .unsupported else { return nil }

        // Decode CGImage
        let decodedImage: CGImage?
        switch filterName {
        case "DCTDecode", "JPXDecode":
            // If custom /Decode array exists (e.g. inverted values), skip to preserve exact appearance
            if dict["Decode"] != nil { return nil }
            decodedImage = decodeViaImageIO(streamData)

        case "FlateDecode":
            // Only convert large photo-like FlateDecode images; preserve small/medium lossless logos & graphics
            guard streamData.count >= level.minFlateBytes,
                  width >= level.minFlateDimension,
                  height >= level.minFlateDimension,
                  dict["SMask"] == nil,
                  dict["Decode"] == nil else {
                return nil
            }
            decodedImage = decodeFlateImage(
                streamData: streamData,
                width: width,
                height: height,
                colorKind: colorKind,
                decodeParms: dict["DecodeParms"]
            )

        default:
            return nil
        }

        guard let sourceImage = decodedImage else { return nil }

        // Decide target dimensions (never resize if image has an /SMask so alpha stays aligned)
        let hasSMask = dict["SMask"] != nil
        let targetImage: CGImage
        if !hasSMask {
            targetImage = downscaleIfNeeded(sourceImage, maxLongEdge: level.maxLongEdgePixels, colorKind: colorKind) ?? sourceImage
        } else {
            targetImage = sourceImage
        }

        // Re-encode to JPEG using ImageIO
        guard let newJPEGData = encodeJPEG(targetImage, quality: level.jpegQuality, isGrayscale: colorKind == .gray) else {
            return nil
        }

        // Strict quality guard: only replace if meaningfully smaller
        let maxAllowedBytes = Int(Double(streamData.count) * (1.0 - level.minSavingsRatio))
        guard newJPEGData.count <= maxAllowedBytes else {
            return nil
        }

        // Build clean updated image dictionary
        var newDict: [String: PDFValue] = [:]
        newDict["Type"] = .name("XObject")
        newDict["Subtype"] = .name("Image")
        newDict["Width"] = .integer(targetImage.width)
        newDict["Height"] = .integer(targetImage.height)
        newDict["BitsPerComponent"] = .integer(8)
        newDict["Filter"] = .name("DCTDecode")
        newDict["Length"] = .integer(newJPEGData.count)

        switch colorKind {
        case .gray:
            newDict["ColorSpace"] = .name("DeviceGray")
        case .rgb:
            if let origCS = dict["ColorSpace"], isICCBasedRGB(origCS, allObjects: allObjects) {
                newDict["ColorSpace"] = origCS
            } else {
                newDict["ColorSpace"] = .name("DeviceRGB")
            }
        case .unsupported:
            return nil
        }

        // Preserve non-encoding metadata keys if present
        for preservedKey in ["SMask", "Interpolate", "Intent", "Metadata", "StructParent", "OC", "Name"] {
            if let val = dict[preservedKey] {
                newDict[preservedKey] = val
            }
        }

        return RecompressedImage(dictionary: newDict, streamData: newJPEGData)
    }

    private static func primaryFilterName(from value: PDFValue?) -> String? {
        guard let value = value else { return nil }
        if let name = value.nameValue { return name }
        if let arr = value.arrayValue, arr.count == 1, let name = arr[0].nameValue {
            return name
        }
        return nil
    }

    private static func resolveColorKind(
        _ value: PDFValue?,
        allObjects: [Int: PDFIndirectObject]
    ) -> ImageColorKind {
        guard let value = value else { return .unsupported }
        let resolved: PDFValue
        if case .indirectRef(let num, _) = value, let obj = allObjects[num] {
            var scanner = PDFScanner(data: obj.rawBody)
            resolved = scanner.parseValue() ?? value
        } else {
            resolved = value
        }

        if let name = resolved.nameValue {
            switch name {
            case "DeviceRGB", "CalRGB": return .rgb
            case "DeviceGray", "CalGray": return .gray
            default: return .unsupported
            }
        }

        if let arr = resolved.arrayValue, let first = arr.first?.nameValue {
            switch first {
            case "DeviceRGB", "CalRGB": return .rgb
            case "DeviceGray", "CalGray": return .gray
            case "ICCBased":
                if arr.count >= 2, case .indirectRef(let profileNum, _) = arr[1],
                   let profileObj = allObjects[profileNum],
                   let n = profileObj.dictionary?["N"]?.intValue {
                    if n == 3 { return .rgb }
                    if n == 1 { return .gray }
                }
                return .unsupported
            default:
                return .unsupported
            }
        }
        return .unsupported
    }

    private static func isICCBasedRGB(_ value: PDFValue, allObjects: [Int: PDFIndirectObject]) -> Bool {
        let resolved: PDFValue
        if case .indirectRef(let num, _) = value, let obj = allObjects[num] {
            var scanner = PDFScanner(data: obj.rawBody)
            resolved = scanner.parseValue() ?? value
        } else {
            resolved = value
        }
        if let arr = resolved.arrayValue, arr.first?.nameValue == "ICCBased" {
            return true
        }
        return false
    }

    private static func decodeViaImageIO(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func decodeFlateImage(
        streamData: Data,
        width: Int,
        height: Int,
        colorKind: ImageColorKind,
        decodeParms: PDFValue?
    ) -> CGImage? {
        guard var pixels = ZlibHelper.decompressZlib(streamData) else { return nil }

        let components = (colorKind == .gray) ? 1 : 3

        if let parms = decodeParms?.dictValue,
           let predictor = parms["Predictor"]?.intValue, predictor > 1 {
            let columns = parms["Columns"]?.intValue ?? width
            let colors = parms["Colors"]?.intValue ?? components
            let bpc = parms["BitsPerComponent"]?.intValue ?? 8
            guard let unpredicted = ZlibHelper.decodePredictor(
                pixels, predictor: predictor, columns: columns, colors: colors, bitsPerComponent: bpc
            ) else {
                return nil
            }
            pixels = unpredicted
        }

        let expectedBytes = width * height * components
        guard pixels.count >= expectedBytes else { return nil }

        let colorSpace: CGColorSpace = (colorKind == .gray)
            ? CGColorSpaceCreateDeviceGray()
            : CGColorSpaceCreateDeviceRGB()

        guard let provider = CGDataProvider(data: pixels as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8 * components,
            bytesPerRow: width * components,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    private static func downscaleIfNeeded(
        _ image: CGImage,
        maxLongEdge: Int,
        colorKind: ImageColorKind
    ) -> CGImage? {
        let w = image.width
        let h = image.height
        let longEdge = max(w, h)
        guard longEdge > maxLongEdge else { return image }

        let scale = Double(maxLongEdge) / Double(longEdge)
        let newW = max(1, Int((Double(w) * scale).rounded()))
        let newH = max(1, Int((Double(h) * scale).rounded()))

        let colorSpace: CGColorSpace
        let bitmapInfo: UInt32
        if colorKind == .gray {
            colorSpace = CGColorSpaceCreateDeviceGray()
            bitmapInfo = CGImageAlphaInfo.none.rawValue
        } else {
            colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
            bitmapInfo = CGImageAlphaInfo.noneSkipLast.rawValue
        }

        guard let ctx = CGContext(
            data: nil,
            width: newW,
            height: newH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: newW, height: newH))
        return ctx.makeImage()
    }

    private static func encodeJPEG(_ image: CGImage, quality: CGFloat, isGrayscale: Bool) -> Data? {
        let imageToEncode: CGImage
        if isGrayscale && image.colorSpace?.model != .monochrome {
            if let ctx = CGContext(
                data: nil,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) {
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                imageToEncode = ctx.makeImage() ?? image
            } else {
                imageToEncode = image
            }
        } else {
            imageToEncode = image
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        CGImageDestinationAddImage(dest, imageToEncode, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }

    private static func countTextCharacters(in doc: PDFDocument) -> Int {
        var total = 0
        for i in 0..<doc.pageCount {
            total += doc.page(at: i)?.string?.count ?? 0
        }
        return total
    }
}
