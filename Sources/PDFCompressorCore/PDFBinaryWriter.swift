import Foundation

enum PDFBinaryWriter {
    static func serialize(value: PDFValue) -> Data {
        var out = Data()
        appendValue(value, to: &out)
        return out
    }

    private static func appendASCII(_ str: String, to out: inout Data) {
        out.append(contentsOf: str.utf8)
    }

    private static func appendValue(_ value: PDFValue, to out: inout Data) {
        switch value {
        case .null:
            appendASCII("null", to: &out)
        case .bool(let b):
            appendASCII(b ? "true" : "false", to: &out)
        case .integer(let i):
            appendASCII("\(i)", to: &out)
        case .real(let r):
            let formatted = String(format: "%.6g", r)
            appendASCII(formatted, to: &out)
        case .name(let name):
            appendASCII("/", to: &out)
            for b in name.utf8 {
                if b < 0x21 || b > 0x7E || b == 0x23 || PDFScanner.isDelimiter(b) {
                    appendASCII(String(format: "#%02X", b), to: &out)
                } else {
                    out.append(b)
                }
            }
        case .literalString(let data):
            out.append(0x28) // (
            out.append(data)
            out.append(0x29) // )
        case .hexString(let data):
            out.append(0x3C) // <
            out.append(data)
            out.append(0x3E) // >
        case .array(let items):
            appendASCII("[", to: &out)
            for (idx, item) in items.enumerated() {
                if idx > 0 { appendASCII(" ", to: &out) }
                appendValue(item, to: &out)
            }
            appendASCII("]", to: &out)
        case .dictionary(let dict):
            appendASCII("<<", to: &out)
            for key in dict.keys.sorted() {
                appendASCII(" ", to: &out)
                appendValue(.name(key), to: &out)
                appendASCII(" ", to: &out)
                if let val = dict[key] {
                    appendValue(val, to: &out)
                }
            }
            appendASCII(" >>", to: &out)
        case .indirectRef(let num, let gen):
            appendASCII("\(num) \(gen) R", to: &out)
        }
    }

    /// Rebuilds the rawBody of a stream object from an updated dictionary and stream bytes.
    static func buildStreamBody(dictionary: [String: PDFValue], streamData: Data) -> Data {
        var out = Data()
        appendValue(.dictionary(dictionary), to: &out)
        appendASCII("\nstream\n", to: &out)
        out.append(streamData)
        appendASCII("\nendstream\n", to: &out)
        return out
    }

    /// Writes a complete, standards-compliant PDF document with a fresh classic xref table.
    static func write(document: ParsedPDFDocument) -> Data {
        var out = Data()
        appendASCII("%PDF-\(document.headerVersion)\n", to: &out)
        // Standard 4-byte binary comment indicating binary content
        out.append(contentsOf: [0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A])

        let sortedNums = document.objects.keys.sorted()
        let maxObjNum = sortedNums.last ?? 0
        var offsets: [Int: (offset: Int, gen: Int)] = [:]

        for objNum in sortedNums {
            guard let obj = document.objects[objNum] else { continue }
            offsets[objNum] = (offset: out.count, gen: obj.genNum)
            appendASCII("\(obj.objNum) \(obj.genNum) obj\n", to: &out)
            out.append(obj.rawBody)
            if let lastByte = obj.rawBody.last, lastByte != 0x0A && lastByte != 0x0D {
                appendASCII("\n", to: &out)
            }
            appendASCII("endobj\n", to: &out)
        }

        // Write classic xref table (single contiguous table 0...maxObjNum)
        let xrefOffset = out.count
        let tableSize = maxObjNum + 1
        appendASCII("xref\n", to: &out)
        appendASCII("0 \(tableSize)\n", to: &out)
        appendASCII("0000000000 65535 f \n", to: &out)

        for num in 1..<tableSize {
            if let entry = offsets[num] {
                let line = String(format: "%010d %05d n \n", entry.offset, entry.gen)
                appendASCII(line, to: &out)
            } else {
                appendASCII("0000000000 65535 f \n", to: &out)
            }
        }

        // Build clean trailer dictionary
        var trailer: [String: PDFValue] = [:]
        trailer["Size"] = .integer(tableSize)
        if let root = document.trailerDict["Root"] {
            trailer["Root"] = root
        }
        if let info = document.trailerDict["Info"] {
            trailer["Info"] = info
        }
        if let id = document.trailerDict["ID"] {
            trailer["ID"] = id
        }

        appendASCII("trailer\n", to: &out)
        appendValue(.dictionary(trailer), to: &out)
        appendASCII("\nstartxref\n\(xrefOffset)\n%%EOF\n", to: &out)
        return out
    }
}
