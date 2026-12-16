import Foundation

// A small zip reader and writer for backups (Phase 8). Written for this app from the zip
// format description (PKWARE APPNOTE): plain zip, no zip64, no encryption, names in UTF-8.
// The file opens in Files, on a PC or Mac, so a backup is never locked inside Glovebox.
// Entries are stored as they are, or deflated (the data files compress well, JPEG photos don't).

struct ZipEntry: Equatable {
    var name: String
    var data: Data
}

enum ZipError: Error, Equatable {
    case notAZip
    case unsupported(String)
    case corrupt(String)
    case tooBig
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) == 1 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        for b in data { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFFFFFF
    }
}

enum ZipWriter {
    /// MS-DOS date and time for the zip headers.
    static func dosDateTime(_ date: Date) -> (time: UInt16, date: UInt16) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year: Int = max(1980, min(2107, c.year ?? 1980))
        let month: Int = c.month ?? 1
        let day: Int = c.day ?? 1
        let hour: Int = c.hour ?? 0
        let minute: Int = c.minute ?? 0
        let second: Int = (c.second ?? 0) / 2
        let d = UInt16(((year - 1980) << 9) | (month << 5) | day)
        let t = UInt16((hour << 11) | (minute << 5) | second)
        return (t, d)
    }

    static func write(_ entries: [ZipEntry], date: Date = Date()) throws -> Data {
        guard entries.count < 0xFFFF else { throw ZipError.tooBig }
        let stamp = dosDateTime(date)
        var out = Data()
        var central = Data()
        for e in entries {
            guard e.data.count < 0x7FFF_FFFF, out.count < 0x7FFF_FFFF else { throw ZipError.tooBig }
            let name = Data(e.name.utf8)
            let crc = CRC32.checksum(e.data)
            var method: UInt16 = 0
            var body = e.data
            // Deflate only when it is worth it; tiny and already-compressed data stays stored.
            if e.data.count > 512, let packed = Deflate.compress(e.data), packed.count < e.data.count * 9 / 10 {
                method = 8
                body = packed
            }
            let offset = UInt32(out.count)

            out.le32(0x04034B50)
            out.le16(20)               // version needed
            out.le16(0x0800)           // flags: names are UTF-8
            out.le16(method)
            out.le16(stamp.time)
            out.le16(stamp.date)
            out.le32(crc)
            out.le32(UInt32(body.count))
            out.le32(UInt32(e.data.count))
            out.le16(UInt16(name.count))
            out.le16(0)                // extra length
            out.append(name)
            out.append(body)

            central.le32(0x02014B50)
            central.le16(20)           // made by
            central.le16(20)           // version needed
            central.le16(0x0800)
            central.le16(method)
            central.le16(stamp.time)
            central.le16(stamp.date)
            central.le32(crc)
            central.le32(UInt32(body.count))
            central.le32(UInt32(e.data.count))
            central.le16(UInt16(name.count))
            central.le16(0)            // extra
            central.le16(0)            // comment
            central.le16(0)            // disk
            central.le16(0)            // internal attributes
            central.le32(0)            // external attributes
            central.le32(offset)
            central.append(name)
        }
        let centralOffset = UInt32(out.count)
        out.append(central)
        out.le32(0x06054B50)
        out.le16(0)
        out.le16(0)
        out.le16(UInt16(entries.count))
        out.le16(UInt16(entries.count))
        out.le32(UInt32(central.count))
        out.le32(centralOffset)
        out.le16(0)
        return out
    }
}

enum ZipReader {
    /// Every entry of the archive, with each checksum verified.
    static func read(_ zip: Data) throws -> [ZipEntry] {
        let d = Data(zip) // zero-based indices
        guard d.count >= 22 else { throw ZipError.notAZip }
        // The end-of-central-directory record is in the last 22 bytes plus any comment.
        var eocd = -1
        var i = d.count - 22
        let stop = max(0, d.count - 22 - 65535)
        while i >= stop {
            if d.u32(i) == 0x06054B50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notAZip }
        let count = Int(d.u16(eocd + 10))
        var pos = Int(d.u32(eocd + 16))
        var out: [ZipEntry] = []
        for _ in 0..<count {
            guard pos + 46 <= d.count, d.u32(pos) == 0x02014B50 else { throw ZipError.corrupt("directory") }
            let flags = d.u16(pos + 8)
            let method = d.u16(pos + 10)
            let crc = d.u32(pos + 16)
            let compSize = Int(d.u32(pos + 20))
            let size = Int(d.u32(pos + 24))
            let nameLen = Int(d.u16(pos + 28))
            let extraLen = Int(d.u16(pos + 30))
            let commentLen = Int(d.u16(pos + 32))
            let local = Int(d.u32(pos + 42))
            guard pos + 46 + nameLen <= d.count else { throw ZipError.corrupt("directory") }
            if flags & 1 != 0 { throw ZipError.unsupported("encrypted entry") }
            if compSize == 0xFFFFFFFF || size == 0xFFFFFFFF || local == 0xFFFFFFFF { throw ZipError.unsupported("zip64") }
            let name = String(decoding: d[(pos + 46)..<(pos + 46 + nameLen)], as: UTF8.self)
            pos += 46 + nameLen + extraLen + commentLen

            guard local + 30 <= d.count, d.u32(local) == 0x04034B50 else { throw ZipError.corrupt(name) }
            let start = local + 30 + Int(d.u16(local + 26)) + Int(d.u16(local + 28))
            guard start + compSize <= d.count else { throw ZipError.corrupt(name) }
            let raw = d[start..<(start + compSize)]
            let data: Data
            switch method {
            case 0: data = Data(raw)
            case 8:
                guard let inflated = Deflate.decompress(Data(raw)) else { throw ZipError.corrupt(name) }
                data = inflated
            default: throw ZipError.unsupported("compression method \(method)")
            }
            guard data.count == size, CRC32.checksum(data) == crc else { throw ZipError.corrupt(name) }
            out.append(ZipEntry(name: name, data: data))
        }
        return out
    }
}

/// Raw deflate (RFC 1951), which is what zip stores. Apple's `.zlib` algorithm is raw deflate.
enum Deflate {
    static func compress(_ data: Data) -> Data? {
        guard let packed = try? (data as NSData).compressed(using: .zlib) else { return nil }
        return packed as Data
    }

    static func decompress(_ data: Data) -> Data? {
        guard let plain = try? (data as NSData).decompressed(using: .zlib) else { return nil }
        return plain as Data
    }
}

private extension Data {
    mutating func le16(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func le32(_ v: UInt32) { le16(UInt16(v & 0xFFFF)); le16(UInt16(v >> 16)) }
    func u16(_ i: Int) -> UInt16 { UInt16(self[i]) | UInt16(self[i + 1]) << 8 }
    func u32(_ i: Int) -> UInt32 { UInt32(u16(i)) | UInt32(u16(i + 2)) << 16 }
}
