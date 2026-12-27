import Compression
import Foundation

// MARK: - Pure-Swift Pieroxy LZString Base64 Codec (RPG Maker MV .rpgsave)

public enum LZStringCodec {
    private static let keyStrBase64 = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=".utf16)

    public static func compressToBase64(_ input: String) -> String {
        let compressed = compress(input, bitsPerChar: 6) { val in
            Int(keyStrBase64[val])
        }
        switch compressed.count % 4 {
        case 0: return compressed
        case 1: return compressed + "==="
        case 2: return compressed + "=="
        case 3: return compressed + "="
        default: return compressed
        }
    }

    public static func decompressFromBase64(_ input: String) -> String? {
        let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let codeUnits = Array(cleaned.utf16)
        var lookup: [UInt16: Int] = [:]
        for i in 0..<keyStrBase64.count {
            lookup[keyStrBase64[i]] = i
        }
        return decompress(length: codeUnits.count, resetValue: 32) { idx in
            guard idx < codeUnits.count, let val = lookup[codeUnits[idx]] else { return 0 }
            return val
        }
    }

    private static func compress(_ uncompressed: String, bitsPerChar: Int, getCharFromInt: (Int) -> Int) -> String {
        let units = Array(uncompressed.utf16)
        guard !units.isEmpty else { return "" }

        var contextDictionary: [String: Int] = [:]
        var contextDictionaryToCreate: Set<String> = []
        var contextC = ""
        var contextWC = ""
        var contextW = ""
        var contextEnlargeIn = 2
        var contextDictSize = 3
        var contextNumBits = 2
        var contextData: [UInt16] = []
        var contextDataVal = 0
        var contextDataPosition = 0

        @inline(__always)
        func writeBit(_ bit: Int) {
            contextDataVal = (contextDataVal << 1) | bit
            if contextDataPosition == bitsPerChar - 1 {
                contextDataPosition = 0
                contextData.append(UInt16(getCharFromInt(contextDataVal)))
                contextDataVal = 0
            } else {
                contextDataPosition += 1
            }
        }

        func writeBits(_ value: Int, count: Int) {
            var v = value
            for _ in 0..<count {
                writeBit(v & 1)
                v >>= 1
            }
        }

        func emitWord(_ word: String) {
            if contextDictionaryToCreate.contains(word) {
                let firstUnit = word.utf16.first ?? 0
                if firstUnit < 256 {
                    writeBits(0, count: contextNumBits)
                    writeBits(Int(firstUnit), count: 8)
                } else {
                    writeBits(1, count: contextNumBits)
                    writeBits(Int(firstUnit), count: 16)
                }
                contextEnlargeIn -= 1
                if contextEnlargeIn == 0 {
                    contextEnlargeIn = 1 << contextNumBits
                    contextNumBits += 1
                }
                contextDictionaryToCreate.remove(word)
            } else {
                let code = contextDictionary[word] ?? 0
                writeBits(code, count: contextNumBits)
            }
            contextEnlargeIn -= 1
            if contextEnlargeIn == 0 {
                contextEnlargeIn = 1 << contextNumBits
                contextNumBits += 1
            }
        }

        for unit in units {
            contextC = String(utf16CodeUnits: [unit], count: 1)
            if contextDictionary[contextC] == nil {
                contextDictionary[contextC] = contextDictSize
                contextDictSize += 1
                contextDictionaryToCreate.insert(contextC)
            }
            contextWC = contextW + contextC
            if contextDictionary[contextWC] != nil {
                contextW = contextWC
            } else {
                emitWord(contextW)
                contextDictionary[contextWC] = contextDictSize
                contextDictSize += 1
                contextW = contextC
            }
        }

        if !contextW.isEmpty {
            emitWord(contextW)
        }

        writeBits(2, count: contextNumBits)
        while true {
            contextDataVal <<= 1
            if contextDataPosition == bitsPerChar - 1 {
                contextData.append(UInt16(getCharFromInt(contextDataVal)))
                break
            } else {
                contextDataPosition += 1
            }
        }
        return String(utf16CodeUnits: contextData, count: contextData.count)
    }

    private static func decompress(length: Int, resetValue: Int, getNextValue: (Int) -> Int) -> String? {
        guard length > 0 else { return "" }
        var dictionary: [String] = ["0", "1", "2"]
        var enlargeIn = 4
        var dictSize = 4
        var numBits = 3
        var entry = ""
        var result: [String] = []
        var w = ""

        var dataVal = getNextValue(0)
        var dataPosition = resetValue
        var dataIndex = 1

        func readBits(_ count: Int) -> Int {
            var bits = 0
            let maxpower = 1 << count
            var power = 1
            while power != maxpower {
                let resb = dataVal & dataPosition
                dataPosition >>= 1
                if dataPosition == 0 {
                    dataPosition = resetValue
                    dataVal = dataIndex < length ? getNextValue(dataIndex) : 0
                    dataIndex += 1
                }
                if resb > 0 {
                    bits |= power
                }
                power <<= 1
            }
            return bits
        }

        let firstFlag = readBits(2)
        let c: String
        switch firstFlag {
        case 0:
            c = String(utf16CodeUnits: [UInt16(readBits(8))], count: 1)
        case 1:
            c = String(utf16CodeUnits: [UInt16(readBits(16))], count: 1)
        case 2:
            return ""
        default:
            return nil
        }

        dictionary.append(c)
        w = c
        result.append(c)

        while true {
            if dataIndex > length {
                return nil
            }
            var cc = readBits(numBits)
            switch cc {
            case 0:
                if dictSize >= dictionary.count {
                    dictionary.append(String(utf16CodeUnits: [UInt16(readBits(8))], count: 1))
                } else {
                    dictionary[dictSize] = String(utf16CodeUnits: [UInt16(readBits(8))], count: 1)
                }
                cc = dictSize
                dictSize += 1
                enlargeIn -= 1
            case 1:
                if dictSize >= dictionary.count {
                    dictionary.append(String(utf16CodeUnits: [UInt16(readBits(16))], count: 1))
                } else {
                    dictionary[dictSize] = String(utf16CodeUnits: [UInt16(readBits(16))], count: 1)
                }
                cc = dictSize
                dictSize += 1
                enlargeIn -= 1
            case 2:
                return result.joined()
            default:
                break
            }

            if enlargeIn == 0 {
                enlargeIn = 1 << numBits
                numBits += 1
            }

            if cc < dictionary.count {
                entry = dictionary[cc]
            } else if cc == dictSize {
                guard let firstUnit = w.utf16.first else { return nil }
                entry = w + String(utf16CodeUnits: [firstUnit], count: 1)
            } else {
                return nil
            }
            result.append(entry)

            if let firstUnit = entry.utf16.first {
                let nextEntry = w + String(utf16CodeUnits: [firstUnit], count: 1)
                if dictSize >= dictionary.count {
                    dictionary.append(nextEntry)
                } else {
                    dictionary[dictSize] = nextEntry
                }
                dictSize += 1
                enlargeIn -= 1
            }

            w = entry
            if enlargeIn == 0 {
                enlargeIn = 1 << numBits
                numBits += 1
            }
        }
    }
}

// MARK: - RFC 1950 Zlib Codec (RPG Maker MZ pako.deflate .rmmzsave)

public enum ZlibCodecError: LocalizedError, Sendable {
    case invalidHeader
    case decompressionFailed
    case compressionFailed

    public var errorDescription: String? {
        switch self {
        case .invalidHeader: return "Invalid zlib stream header."
        case .decompressionFailed: return "Failed to decompress zlib data."
        case .compressionFailed: return "Failed to compress zlib data."
        }
    }
}

public enum ZlibCodec {
    /// Compresses raw bytes into an RFC 1950 zlib stream (`0x78 0x9C` + raw deflate + Adler-32).
    public static func compress(_ data: Data) throws -> Data {
        let rawDeflate = try process(data: data, operation: COMPRESSION_STREAM_ENCODE)
        var out = Data([0x78, 0x9C])
        out.append(rawDeflate)
        let adler = adler32(data)
        out.append(UInt8((adler >> 24) & 0xFF))
        out.append(UInt8((adler >> 16) & 0xFF))
        out.append(UInt8((adler >> 8) & 0xFF))
        out.append(UInt8(adler & 0xFF))
        return out
    }

    /// Decompresses an RFC 1950 zlib stream (with graceful fallback if raw deflate bytes are passed).
    public static func decompress(_ data: Data) throws -> Data {
        let bytes = [UInt8](data)
        if bytes.count >= 6 && (bytes[0] & 0x0F) == 0x08 && ((Int(bytes[0]) << 8) | Int(bytes[1])) % 31 == 0 {
            let fdict = (bytes[1] & 0x20) != 0
            let headerLen = fdict ? 6 : 2
            guard bytes.count > headerLen + 4 else { throw ZlibCodecError.invalidHeader }
            let rawSlice = Data(bytes[headerLen..<(bytes.count - 4)])
            return try process(data: rawSlice, operation: COMPRESSION_STREAM_DECODE)
        }
        return try process(data: data, operation: COMPRESSION_STREAM_DECODE)
    }

    private static func process(data: Data, operation: compression_stream_operation) throws -> Data {
        let algorithm = COMPRESSION_ZLIB
        let streamPointer = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPointer.deallocate() }

        var status = compression_stream_init(streamPointer, operation, algorithm)
        guard status != COMPRESSION_STATUS_ERROR else {
            throw operation == COMPRESSION_STREAM_ENCODE ? ZlibCodecError.compressionFailed : ZlibCodecError.decompressionFailed
        }
        defer { compression_stream_destroy(streamPointer) }

        let bufferSize = 65_536
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { dstBuffer.deallocate() }

        var output = Data()
        try data.withUnsafeBytes { rawBuf in
            let srcBase = rawBuf.bindMemory(to: UInt8.self).baseAddress
            streamPointer.pointee.src_ptr = srcBase ?? UnsafePointer<UInt8>(bitPattern: 1)!
            streamPointer.pointee.src_size = rawBuf.count

            repeat {
                streamPointer.pointee.dst_ptr = dstBuffer
                streamPointer.pointee.dst_size = bufferSize
                let flags: Int32 = Int32(COMPRESSION_STREAM_FINALIZE.rawValue)
                status = compression_stream_process(streamPointer, flags)
                if status == COMPRESSION_STATUS_ERROR {
                    throw operation == COMPRESSION_STREAM_ENCODE ? ZlibCodecError.compressionFailed : ZlibCodecError.decompressionFailed
                }
                let produced = bufferSize - streamPointer.pointee.dst_size
                if produced > 0 {
                    output.append(dstBuffer, count: produced)
                }
            } while status == COMPRESSION_STATUS_OK && streamPointer.pointee.dst_size == 0
        }
        return output
    }

    private static func adler32(_ data: Data) -> UInt32 {
        let mod: UInt32 = 65521
        var a: UInt32 = 1
        var b: UInt32 = 0
        for byte in data {
            a = (a + UInt32(byte)) % mod
            b = (b + a) % mod
        }
        return (b << 16) | a
    }
}
