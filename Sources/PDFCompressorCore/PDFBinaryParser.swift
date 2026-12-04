import Foundation

// MARK: - Lightweight PDF Value AST (for dictionaries & trailers)

indirect enum PDFValue: Equatable {
    case null
    case bool(Bool)
    case integer(Int)
    case real(Double)
    case name(String)
    case literalString(Data)
    case hexString(Data)
    case array([PDFValue])
    case dictionary([String: PDFValue])
    case indirectRef(Int, Int)

    var intValue: Int? {
        if case .integer(let v) = self { return v }
        if case .real(let v) = self { return Int(v) }
        return nil
    }

    var nameValue: String? {
        if case .name(let s) = self { return s }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    var arrayValue: [PDFValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    var dictValue: [String: PDFValue]? {
        if case .dictionary(let d) = self { return d }
        return nil
    }
}

/// Represents a parsed indirect PDF object.
struct PDFIndirectObject {
    let objNum: Int
    let genNum: Int
    /// Exact raw bytes between `N G obj` and `endobj` (trimmed of leading/trailing whitespace).
    var rawBody: Data
    /// For stream objects, parsed dictionary and raw stream bytes.
    var dictionary: [String: PDFValue]?
    var streamData: Data?
    var isStream: Bool { streamData != nil }
}

struct ParsedPDFDocument {
    let headerVersion: String
    var objects: [Int: PDFIndirectObject]
    let trailerDict: [String: PDFValue]
}

// MARK: - Byte Scanner

struct PDFScanner {
    let bytes: [UInt8]
    var pos: Int

    init(data: Data, offset: Int = 0) {
        self.bytes = Array(data)
        self.pos = offset
    }

    init(bytes: [UInt8], offset: Int = 0) {
        self.bytes = bytes
        self.pos = offset
    }

    var isAtEnd: Bool { pos >= bytes.count }

    static func isWhitespace(_ b: UInt8) -> Bool {
        b == 0x00 || b == 0x09 || b == 0x0A || b == 0x0C || b == 0x0D || b == 0x20
    }

    static func isDelimiter(_ b: UInt8) -> Bool {
        switch b {
        case 0x28, 0x29, // ( )
             0x3C, 0x3E, // < >
             0x5B, 0x5D, // [ ]
             0x7B, 0x7D, // { }
             0x2F, 0x25: // / %
            return true
        default:
            return false
        }
    }

    mutating func skipWhitespaceAndComments() {
        while pos < bytes.count {
            let b = bytes[pos]
            if Self.isWhitespace(b) {
                pos += 1
            } else if b == 0x25 { // '%' comment
                pos += 1
                while pos < bytes.count && bytes[pos] != 0x0A && bytes[pos] != 0x0D {
                    pos += 1
                }
            } else {
                break
            }
        }
    }

    mutating func readToken() -> String? {
        skipWhitespaceAndComments()
        guard pos < bytes.count else { return nil }
        let start = pos
        while pos < bytes.count && !Self.isWhitespace(bytes[pos]) && !Self.isDelimiter(bytes[pos]) {
            pos += 1
        }
        if pos == start { return nil }
        return String(bytes: bytes[start..<pos], encoding: .isoLatin1)
    }

    mutating func parseValue() -> PDFValue? {
        skipWhitespaceAndComments()
        guard pos < bytes.count else { return nil }
        let b = bytes[pos]

        // Dictionary << ... >> or Hex String < ... >
        if b == 0x3C { // '<'
            if pos + 1 < bytes.count && bytes[pos + 1] == 0x3C {
                return parseDictionary()
            } else {
                return parseHexString()
            }
        }

        // Array [ ... ]
        if b == 0x5B { // '['
            return parseArray()
        }

        // Literal string ( ... )
        if b == 0x28 { // '('
            return parseLiteralString()
        }

        // Name /Foo
        if b == 0x2F { // '/'
            return parseName()
        }

        // Keyword, boolean, null, number, or indirect reference (N G R)
        let savedPos = pos
        guard let token = readToken() else { return nil }
        if token == "true" { return .bool(true) }
        if token == "false" { return .bool(false) }
        if token == "null" { return .null }

        if let intVal = Int(token) {
            // Check for indirect reference: N G R
            let afterFirst = pos
            if let genTok = readToken(), let genVal = Int(genTok), genVal >= 0,
               let rTok = readToken(), rTok == "R" {
                return .indirectRef(intVal, genVal)
            }
            pos = afterFirst
            return .integer(intVal)
        }

        if let realVal = Double(token) {
            return .real(realVal)
        }

        pos = savedPos
        return nil
    }

    mutating func parseName() -> PDFValue? {
        guard pos < bytes.count && bytes[pos] == 0x2F else { return nil }
        pos += 1
        var out: [UInt8] = []
        while pos < bytes.count && !Self.isWhitespace(bytes[pos]) && !Self.isDelimiter(bytes[pos]) {
            if bytes[pos] == 0x23 && pos + 2 < bytes.count { // #XX hex escape
                let h1 = bytes[pos + 1]
                let h2 = bytes[pos + 2]
                if let hexStr = String(bytes: [h1, h2], encoding: .ascii),
                   let decoded = UInt8(hexStr, radix: 16) {
                    out.append(decoded)
                    pos += 3
                    continue
                }
            }
            out.append(bytes[pos])
            pos += 1
        }
        return .name(String(bytes: out, encoding: .utf8) ?? String(bytes: out, encoding: .isoLatin1) ?? "")
    }

    mutating func parseDictionary() -> PDFValue? {
        guard pos + 1 < bytes.count && bytes[pos] == 0x3C && bytes[pos + 1] == 0x3C else { return nil }
        pos += 2
        var dict: [String: PDFValue] = [:]
        while pos < bytes.count {
            skipWhitespaceAndComments()
            if pos + 1 < bytes.count && bytes[pos] == 0x3E && bytes[pos + 1] == 0x3E {
                pos += 2
                return .dictionary(dict)
            }
            guard let keyVal = parseName(), case .name(let key) = keyVal else {
                break
            }
            guard let val = parseValue() else {
                break
            }
            dict[key] = val
        }
        return .dictionary(dict)
    }

    mutating func parseArray() -> PDFValue? {
        guard pos < bytes.count && bytes[pos] == 0x5B else { return nil }
        pos += 1
        var items: [PDFValue] = []
        while pos < bytes.count {
            skipWhitespaceAndComments()
            if pos < bytes.count && bytes[pos] == 0x5D {
                pos += 1
                return .array(items)
            }
            guard let v = parseValue() else { break }
            items.append(v)
        }
        return .array(items)
    }

    mutating func parseLiteralString() -> PDFValue? {
        guard pos < bytes.count && bytes[pos] == 0x28 else { return nil }
        pos += 1
        var depth = 1
        var out: [UInt8] = []
        while pos < bytes.count && depth > 0 {
            let b = bytes[pos]
            pos += 1
            if b == 0x5C { // backslash escape
                if pos < bytes.count {
                    out.append(b)
                    out.append(bytes[pos])
                    pos += 1
                }
            } else if b == 0x28 {
                depth += 1
                out.append(b)
            } else if b == 0x29 {
                depth -= 1
                if depth > 0 { out.append(b) }
            } else {
                out.append(b)
            }
        }
        return .literalString(Data(out))
    }

    mutating func parseHexString() -> PDFValue? {
        guard pos < bytes.count && bytes[pos] == 0x3C else { return nil }
        pos += 1
        var hexChars: [UInt8] = []
        while pos < bytes.count && bytes[pos] != 0x3E {
            let b = bytes[pos]
            if !Self.isWhitespace(b) {
                hexChars.append(b)
            }
            pos += 1
        }
        if pos < bytes.count && bytes[pos] == 0x3E { pos += 1 }
        return .hexString(Data(hexChars))
    }
}

// MARK: - Full PDF Parser (Classic XRef + PDF 1.5+ XRef Streams + ObjStm)

enum PDFBinaryParser {
    private enum XRefEntry {
        case inUse(offset: Int, gen: Int)
        case compressed(objStmNum: Int, index: Int)
        case free
    }

    static func parse(data: Data) throws -> ParsedPDFDocument {
        // 1. Validate PDF header
        let headerScanLen = min(data.count, 1024)
        guard headerScanLen >= 8,
              let headerStr = String(data: data.subdata(in: 0..<headerScanLen), encoding: .isoLatin1),
              let headerRange = headerStr.range(of: "%PDF-") else {
            throw PDFCompressionError.notAPDF
        }

        let afterPrefix = headerStr[headerRange.upperBound...]
        let versionLine = afterPrefix.prefix(while: { $0 != "\n" && $0 != "\r" })
        let headerVersion = String(versionLine.prefix(3))

        let bytes = Array(data)

        // 2. Locate startxref near EOF
        let startXRefOffset = try findStartXRef(bytes: bytes)

        // 3. Walk XRef chain (/Prev) to collect active object locations & trailer
        var entries: [Int: XRefEntry] = [:]
        var primaryTrailer: [String: PDFValue]?
        var visitedXRefs: Set<Int> = []
        var nextXRefOffset: Int? = startXRefOffset

        while let xrefOff = nextXRefOffset {
            if visitedXRefs.contains(xrefOff) { break }
            visitedXRefs.insert(xrefOff)

            var scanner = PDFScanner(bytes: bytes, offset: xrefOff)
            scanner.skipWhitespaceAndComments()

            if startsWith(bytes: bytes, at: scanner.pos, ascii: "xref") {
                let (sectionEntries, trailer) = try parseClassicXRef(bytes: bytes, offset: scanner.pos)
                if primaryTrailer == nil {
                    primaryTrailer = trailer
                }
                for (num, entry) in sectionEntries where entries[num] == nil {
                    entries[num] = entry
                }
                if let prev = trailer["Prev"]?.intValue {
                    nextXRefOffset = prev
                } else {
                    nextXRefOffset = nil
                }
            } else {
                // PDF 1.5+ Cross-Reference Stream
                let (sectionEntries, trailer) = try parseXRefStream(bytes: bytes, offset: scanner.pos)
                if primaryTrailer == nil {
                    primaryTrailer = trailer
                }
                for (num, entry) in sectionEntries where entries[num] == nil {
                    entries[num] = entry
                }
                if let prev = trailer["Prev"]?.intValue {
                    nextXRefOffset = prev
                } else {
                    nextXRefOffset = nil
                }
            }
        }

        guard let trailer = primaryTrailer else {
            throw PDFCompressionError.unsupportedStructure("PDF trailer not found")
        }

        if trailer["Encrypt"] != nil {
            throw PDFCompressionError.encryptedPDF
        }

        // 4. First pass: parse all regular in-use indirect objects
        var objects: [Int: PDFIndirectObject] = [:]
        var objStmNumsNeeded: Set<Int> = []

        for (objNum, entry) in entries {
            switch entry {
            case .inUse(let offset, _):
                if let obj = parseIndirectObject(bytes: bytes, at: offset, resolveLength: { refNum in
                    // Quick lookup for indirect /Length N G R
                    if case .inUse(let lenOff, _) = entries[refNum] {
                        return parseStandaloneIntegerObject(bytes: bytes, at: lenOff)
                    }
                    return nil
                }) {
                    // Skip XRef stream objects themselves when rewriting with classic xref
                    if obj.dictionary?["Type"]?.nameValue == "XRef" {
                        continue
                    }
                    objects[objNum] = obj
                }
            case .compressed(let stmNum, _):
                objStmNumsNeeded.insert(stmNum)
            case .free:
                break
            }
        }

        // 5. Unpack compressed objects from /ObjStm so all objects become clean top-level objects
        for stmNum in objStmNumsNeeded {
            guard let stmObj = objects[stmNum],
                  stmObj.dictionary?["Type"]?.nameValue == "ObjStm",
                  let dict = stmObj.dictionary,
                  let rawStm = stmObj.streamData,
                  let nCount = dict["N"]?.intValue,
                  let firstOffset = dict["First"]?.intValue else {
                continue
            }

            let decoded: Data
            if dict["Filter"]?.nameValue == "FlateDecode" {
                guard let dec = ZlibHelper.decompressZlib(rawStm) else { continue }
                decoded = dec
            } else {
                decoded = rawStm
            }

            let unpacked = unpackObjectStream(decoded: decoded, count: nCount, firstOffset: firstOffset)
            for (uObjNum, uBody) in unpacked {
                // Only keep if xref actually points this object to this ObjStm
                if case .compressed(let expectedStm, _) = entries[uObjNum], expectedStm == stmNum {
                    var bodyScanner = PDFScanner(data: uBody)
                    let parsedDict = bodyScanner.parseValue()?.dictValue
                    objects[uObjNum] = PDFIndirectObject(
                        objNum: uObjNum,
                        genNum: 0,
                        rawBody: uBody,
                        dictionary: parsedDict,
                        streamData: nil
                    )
                }
            }
            // Remove the ObjStm itself since all its live objects are now unpacked
            objects.removeValue(forKey: stmNum)
        }

        return ParsedPDFDocument(
            headerVersion: headerVersion.isEmpty ? "1.4" : headerVersion,
            objects: objects,
            trailerDict: trailer
        )
    }

    // MARK: - Helpers

    private static func findStartXRef(bytes: [UInt8]) throws -> Int {
        let searchWindow = min(bytes.count, 4096)
        let start = bytes.count - searchWindow
        let tailSlice = bytes[start..<bytes.count]
        guard let tailStr = String(bytes: tailSlice, encoding: .isoLatin1),
              let range = tailStr.range(of: "startxref", options: .backwards) else {
            throw PDFCompressionError.unsupportedStructure("startxref not found")
        }
        let after = tailStr[range.upperBound...]
        let tokens = after.split(whereSeparator: { $0.isWhitespace })
        guard let offsetStr = tokens.first, let offset = Int(offsetStr), offset >= 0, offset < bytes.count else {
            throw PDFCompressionError.unsupportedStructure("Invalid startxref offset")
        }
        return offset
    }

    private static func startsWith(bytes: [UInt8], at offset: Int, ascii: String) -> Bool {
        let target = Array(ascii.utf8)
        guard offset + target.count <= bytes.count else { return false }
        for i in 0..<target.count {
            if bytes[offset + i] != target[i] { return false }
        }
        return true
    }

    private static func parseClassicXRef(
        bytes: [UInt8],
        offset: Int
    ) throws -> ([Int: XRefEntry], [String: PDFValue]) {
        var scanner = PDFScanner(bytes: bytes, offset: offset)
        guard scanner.readToken() == "xref" else {
            throw PDFCompressionError.unsupportedStructure("Invalid xref header")
        }

        var entries: [Int: XRefEntry] = [:]

        while !scanner.isAtEnd {
            scanner.skipWhitespaceAndComments()
            if startsWith(bytes: bytes, at: scanner.pos, ascii: "trailer") {
                _ = scanner.readToken()
                break
            }
            guard let firstTok = scanner.readToken(), let firstObj = Int(firstTok),
                  let countTok = scanner.readToken(), let count = Int(countTok) else {
                break
            }
            for i in 0..<count {
                guard let offTok = scanner.readToken(), let off = Int(offTok),
                      let genTok = scanner.readToken(), let gen = Int(genTok),
                      let flagTok = scanner.readToken() else {
                    break
                }
                let objNum = firstObj + i
                if flagTok == "n" && off > 0 {
                    entries[objNum] = .inUse(offset: off, gen: gen)
                } else {
                    entries[objNum] = .free
                }
            }
        }

        guard let trailerVal = scanner.parseValue(), case .dictionary(let trailerDict) = trailerVal else {
            throw PDFCompressionError.unsupportedStructure("Invalid trailer dictionary")
        }
        return (entries, trailerDict)
    }

    private static func parseXRefStream(
        bytes: [UInt8],
        offset: Int
    ) throws -> ([Int: XRefEntry], [String: PDFValue]) {
        guard let xrefObj = parseIndirectObject(bytes: bytes, at: offset, resolveLength: { _ in nil }),
              let dict = xrefObj.dictionary,
              let rawStream = xrefObj.streamData else {
            throw PDFCompressionError.unsupportedStructure("Unreadable XRef stream")
        }

        var decoded = rawStream
        if dict["Filter"]?.nameValue == "FlateDecode" {
            guard let infl = ZlibHelper.decompressZlib(rawStream) else {
                throw PDFCompressionError.unsupportedStructure("XRef stream decompression failed")
            }
            decoded = infl
        }

        if let decodeParms = dict["DecodeParms"]?.dictValue,
           let predictor = decodeParms["Predictor"]?.intValue, predictor > 1 {
            let columns = decodeParms["Columns"]?.intValue ?? 1
            let colors = decodeParms["Colors"]?.intValue ?? 1
            let bpc = decodeParms["BitsPerComponent"]?.intValue ?? 8
            guard let unpredicted = ZlibHelper.decodePredictor(
                decoded, predictor: predictor, columns: columns, colors: colors, bitsPerComponent: bpc
            ) else {
                throw PDFCompressionError.unsupportedStructure("Unsupported XRef predictor")
            }
            decoded = unpredicted
        }

        guard let wArray = dict["W"]?.arrayValue, wArray.count == 3,
              let w0 = wArray[0].intValue,
              let w1 = wArray[1].intValue,
              let w2 = wArray[2].intValue else {
            throw PDFCompressionError.unsupportedStructure("Missing /W field in XRef stream")
        }

        let size = dict["Size"]?.intValue ?? 0
        var indexPairs: [(Int, Int)] = []
        if let idxArr = dict["Index"]?.arrayValue, idxArr.count >= 2 {
            var i = 0
            while i + 1 < idxArr.count {
                if let start = idxArr[i].intValue, let count = idxArr[i + 1].intValue {
                    indexPairs.append((start, count))
                }
                i += 2
            }
        } else {
            indexPairs = [(0, size)]
        }

        let entryWidth = w0 + w1 + w2
        guard entryWidth > 0 else {
            throw PDFCompressionError.unsupportedStructure("Zero XRef entry width")
        }

        let streamBytes = Array(decoded)
        var cursor = 0
        var entries: [Int: XRefEntry] = [:]

        func readBigEndian(_ count: Int) -> Int {
            var val = 0
            for _ in 0..<count {
                if cursor < streamBytes.count {
                    val = (val << 8) | Int(streamBytes[cursor])
                    cursor += 1
                }
            }
            return val
        }

        for (startObj, count) in indexPairs {
            for i in 0..<count {
                guard cursor + entryWidth <= streamBytes.count else { break }
                let type = w0 == 0 ? 1 : readBigEndian(w0)
                let f2 = readBigEndian(w1)
                let f3 = readBigEndian(w2)
                let objNum = startObj + i

                switch type {
                case 0:
                    entries[objNum] = .free
                case 1:
                    if f2 > 0 {
                        entries[objNum] = .inUse(offset: f2, gen: f3)
                    }
                case 2:
                    entries[objNum] = .compressed(objStmNum: f2, index: f3)
                default:
                    break
                }
            }
        }

        return (entries, dict)
    }

    private static func parseStandaloneIntegerObject(bytes: [UInt8], at offset: Int) -> Int? {
        var scanner = PDFScanner(bytes: bytes, offset: offset)
        guard scanner.readToken() != nil,
              scanner.readToken() != nil,
              scanner.readToken() == "obj",
              let val = scanner.parseValue()?.intValue else {
            return nil
        }
        return val
    }

    private static func parseIndirectObject(
        bytes: [UInt8],
        at offset: Int,
        resolveLength: (Int) -> Int?
    ) -> PDFIndirectObject? {
        guard offset >= 0 && offset < bytes.count else { return nil }
        var scanner = PDFScanner(bytes: bytes, offset: offset)
        guard let numTok = scanner.readToken(), let objNum = Int(numTok),
              let genTok = scanner.readToken(), let genNum = Int(genTok),
              scanner.readToken() == "obj" else {
            return nil
        }

        scanner.skipWhitespaceAndComments()
        let bodyStart = scanner.pos

        // Try to parse leading value to check if this is a dictionary + stream object
        let valueVal = scanner.parseValue()
        let afterValuePos = scanner.pos
        scanner.skipWhitespaceAndComments()

        if let dict = valueVal?.dictValue, startsWith(bytes: bytes, at: scanner.pos, ascii: "stream") {
            scanner.pos += 6 // skip "stream"
            // PDF spec: stream keyword must be followed by CRLF or LF (or CR)
            if scanner.pos < bytes.count && bytes[scanner.pos] == 0x0D {
                scanner.pos += 1
                if scanner.pos < bytes.count && bytes[scanner.pos] == 0x0A {
                    scanner.pos += 1
                }
            } else if scanner.pos < bytes.count && bytes[scanner.pos] == 0x0A {
                scanner.pos += 1
            }

            let streamStart = scanner.pos
            var streamLen: Int?
            if let directLen = dict["Length"]?.intValue {
                streamLen = directLen
            } else if case .indirectRef(let refNum, _) = dict["Length"] {
                streamLen = resolveLength(refNum)
            }

            let streamEnd: Int
            if let len = streamLen, streamStart + len <= bytes.count {
                streamEnd = streamStart + len
            } else if let foundEnd = findKeyword(bytes: bytes, from: streamStart, ascii: "endstream") {
                var e = foundEnd
                if e > streamStart && bytes[e - 1] == 0x0A { e -= 1 }
                if e > streamStart && bytes[e - 1] == 0x0D { e -= 1 }
                streamEnd = e
            } else {
                return nil
            }

            // Find endobj after streamEnd
            let searchEndObjFrom = streamEnd
            guard let endObjPos = findKeyword(bytes: bytes, from: searchEndObjFrom, ascii: "endobj") else {
                return nil
            }

            let rawBody = Data(bytes[bodyStart..<endObjPos])
            let streamData = Data(bytes[streamStart..<streamEnd])
            return PDFIndirectObject(
                objNum: objNum,
                genNum: genNum,
                rawBody: rawBody,
                dictionary: dict,
                streamData: streamData
            )
        } else {
            // Non-stream object: copy exact raw bytes up to `endobj`
            guard let endObjPos = findKeyword(bytes: bytes, from: max(bodyStart, afterValuePos), ascii: "endobj") else {
                return nil
            }
            let rawBody = Data(bytes[bodyStart..<endObjPos])
            return PDFIndirectObject(
                objNum: objNum,
                genNum: genNum,
                rawBody: rawBody,
                dictionary: valueVal?.dictValue,
                streamData: nil
            )
        }
    }

    private static func findKeyword(bytes: [UInt8], from start: Int, ascii: String) -> Int? {
        let pat = Array(ascii.utf8)
        let patLen = pat.count
        guard start >= 0 && start + patLen <= bytes.count else { return nil }
        let limit = bytes.count - patLen
        var i = start
        while i <= limit {
            if bytes[i] == pat[0] {
                var matched = true
                for j in 1..<patLen {
                    if bytes[i + j] != pat[j] {
                        matched = false
                        break
                    }
                }
                if matched {
                    // Ensure word boundary before/after
                    let beforeOK = (i == 0) || PDFScanner.isWhitespace(bytes[i - 1]) || PDFScanner.isDelimiter(bytes[i - 1])
                    let afterOK = (i + patLen == bytes.count) || PDFScanner.isWhitespace(bytes[i + patLen]) || PDFScanner.isDelimiter(bytes[i + patLen])
                    if beforeOK && afterOK {
                        return i
                    }
                }
            }
            i += 1
        }
        return nil
    }

    private static func unpackObjectStream(decoded: Data, count: Int, firstOffset: Int) -> [(Int, Data)] {
        let bytes = Array(decoded)
        guard firstOffset <= bytes.count else { return [] }
        var scanner = PDFScanner(bytes: bytes, offset: 0)
        var pairs: [(Int, Int)] = []
        for _ in 0..<count {
            guard let objTok = scanner.readToken(), let objNum = Int(objTok),
                  let offTok = scanner.readToken(), let relOff = Int(offTok) else {
                break
            }
            pairs.append((objNum, firstOffset + relOff))
        }

        var result: [(Int, Data)] = []
        for idx in 0..<pairs.count {
            let (objNum, start) = pairs[idx]
            let end = (idx + 1 < pairs.count) ? pairs[idx + 1].1 : bytes.count
            if start >= 0 && start < end && end <= bytes.count {
                result.append((objNum, Data(bytes[start..<end])))
            }
        }
        return result
    }
}
