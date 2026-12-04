import Foundation
import Compression

enum ZlibHelper {
    /// Decompresses a standard RFC 1950 zlib-wrapped stream (used by PDF /FlateDecode).
    static func decompressZlib(_ data: Data) -> Data? {
        guard data.count > 2 else { return nil }
        let cmf = data[data.startIndex]
        let flg = data[data.startIndex + 1]

        // Validate zlib header (CM=8 deflate, checksum mod 31 == 0)
        guard (cmf & 0x0F) == 8, ((Int(cmf) * 256 + Int(flg)) % 31) == 0 else {
            // Fallback: try raw deflate directly
            return decompressRawDeflate(data)
        }

        var headerLength = 2
        if (flg & 0x20) != 0 {
            headerLength += 4 // FDICT present
        }
        guard data.count > headerLength else { return nil }

        // Strip 2-byte (or 6-byte) zlib header; raw deflate ignores trailing 4-byte Adler-32.
        let rawPayload = data.subdata(in: headerLength..<data.count)
        return decompressRawDeflate(rawPayload)
    }

    private static func decompressRawDeflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }

        let dummyDst = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        let dummySrc = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer {
            dummyDst.deallocate()
            dummySrc.deallocate()
        }

        var stream = compression_stream(
            dst_ptr: dummyDst,
            dst_size: 0,
            src_ptr: UnsafePointer(dummySrc),
            src_size: 0,
            state: nil
        )
        let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard initStatus == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = 65_536
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { dstBuffer.deallocate() }

        var output = Data()

        let success: Bool = data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return false }
            stream.src_ptr = base
            stream.src_size = data.count

            while true {
                stream.dst_ptr = dstBuffer
                stream.dst_size = chunkSize

                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    output.append(dstBuffer, count: produced)
                }

                switch status {
                case COMPRESSION_STATUS_OK:
                    continue
                case COMPRESSION_STATUS_END:
                    return true
                default:
                    return false
                }
            }
        }

        return success ? output : nil
    }

    /// Applies PNG / TIFF predictor decoding for PDF FlateDecode streams (e.g. XRef streams).
    static func decodePredictor(
        _ data: Data,
        predictor: Int,
        columns: Int,
        colors: Int = 1,
        bitsPerComponent: Int = 8
    ) -> Data? {
        if predictor == 1 { return data }
        guard predictor >= 10 && predictor <= 15 else {
            return nil // TIFF predictor 2 not needed for XRef streams; skip unsupported image predictors safely
        }

        let bytesPerPixel = max(1, (colors * bitsPerComponent + 7) / 8)
        let rowBytes = (columns * colors * bitsPerComponent + 7) / 8
        let stride = rowBytes + 1 // +1 filter type byte per row
        guard stride > 1, data.count % stride == 0 else { return nil }

        let rowCount = data.count / stride
        var out = Data(capacity: rowCount * rowBytes)
        var prevRow = [UInt8](repeating: 0, count: rowBytes)
        var currRow = [UInt8](repeating: 0, count: rowBytes)

        data.withUnsafeBytes { rawBuf in
            let bytes = rawBuf.bindMemory(to: UInt8.self)
            for r in 0..<rowCount {
                let rowStart = r * stride
                let filter = bytes[rowStart]

                for i in 0..<rowBytes {
                    let x = bytes[rowStart + 1 + i]
                    let a: UInt8 = i >= bytesPerPixel ? currRow[i - bytesPerPixel] : 0
                    let b: UInt8 = prevRow[i]
                    let c: UInt8 = i >= bytesPerPixel ? prevRow[i - bytesPerPixel] : 0

                    switch filter {
                    case 0: // None
                        currRow[i] = x
                    case 1: // Sub
                        currRow[i] = x &+ a
                    case 2: // Up
                        currRow[i] = x &+ b
                    case 3: // Average
                        let avg = UInt8((Int(a) + Int(b)) / 2)
                        currRow[i] = x &+ avg
                    case 4: // Paeth
                        let p = Int(a) + Int(b) - Int(c)
                        let pa = abs(p - Int(a))
                        let pb = abs(p - Int(b))
                        let pc = abs(p - Int(c))
                        let pr: UInt8
                        if pa <= pb && pa <= pc {
                            pr = a
                        } else if pb <= pc {
                            pr = b
                        } else {
                            pr = c
                        }
                        currRow[i] = x &+ pr
                    default:
                        currRow[i] = x
                    }
                }
                out.append(contentsOf: currRow)
                swap(&prevRow, &currRow)
            }
        }
        return out
    }
}
