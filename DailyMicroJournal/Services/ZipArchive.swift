import Compression
import Foundation
import zlib

/// Just enough of the zip format for backups: writing stored entries, and reading stored and
/// deflated ones, which is what the Android app writes.
enum ZipError: Error {
    case notZip, damaged
}

private enum Signature {
    static let local: UInt32 = 0x0403_4b50
    static let central: UInt32 = 0x0201_4b50
    static let end: UInt32 = 0x0605_4b50
    static let end64: UInt32 = 0x0606_4b50
    static let locator64: UInt32 = 0x0706_4b50
}

/// Above these a value moves to the zip64 extension.
private let max32 = UInt64(UInt32.max)
private let max16 = Int(UInt16.max)
private let chunkSize = 1 << 20

private func checksum(_ crc: uLong, _ data: Data) -> uLong {
    data.withUnsafeBytes { buffer in
        crc32(crc, buffer.bindMemory(to: Bytef.self).baseAddress, uInt(buffer.count))
    }
}

private extension Data {
    mutating func le16(_ value: UInt16) { Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) } }
    mutating func le32(_ value: UInt32) { Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) } }
    mutating func le64(_ value: UInt64) { Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) } }

    /// The little-endian number of `count` bytes at `offset` from the start. Throws past the end.
    func number(at offset: Int, count: Int) throws -> UInt64 {
        guard offset >= 0, offset + count <= self.count else { throw ZipError.damaged }
        var value: UInt64 = 0
        for index in 0..<count {
            value |= UInt64(self[startIndex + offset + index]) << (8 * index)
        }
        return value
    }

    func u16(_ offset: Int) throws -> Int { Int(try number(at: offset, count: 2)) }
    func u32(_ offset: Int) throws -> UInt32 { UInt32(try number(at: offset, count: 4)) }
    func u64(_ offset: Int) throws -> UInt64 { try number(at: offset, count: 8) }
}

// MARK: - Writing

/// Writes a zip to a file. Nothing is compressed: photos and videos already are, and the rest is
/// small. Each entry's size and CRC sit in its own header, which Android's reader needs.
final class ZipWriter {
    private let handle: FileHandle
    private var directory = Data()
    private var count = 0
    private var offset: UInt64 = 0
    private let time: UInt16
    private let date: UInt16

    init(url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        handle = try FileHandle(forWritingTo: url)
        let now = Calendar(identifier: .gregorian)
            .dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date())
        time = UInt16(now.hour! << 11 | now.minute! << 5 | now.second! / 2)
        date = UInt16(min(max(now.year! - 1980, 0), 127) << 9 | now.month! << 5 | now.day!)
    }

    deinit { try? handle.close() }

    func add(_ name: String, data: Data) throws {
        try begin(name, size: UInt64(data.count), crc: UInt32(checksum(0, data)))
        try write(data)
    }

    func add(_ name: String, file: URL) throws {
        // Read once for the CRC and size, then again to copy.
        var crc: uLong = 0
        var size: UInt64 = 0
        try forEachChunk(of: file) {
            crc = checksum(crc, $0)
            size += UInt64($0.count)
        }
        try begin(name, size: size, crc: UInt32(crc))
        try forEachChunk(of: file) { try write($0) }
    }

    func finish() throws {
        let directoryOffset = offset
        let directorySize = UInt64(directory.count)
        try write(directory)

        var tail = Data()
        if count >= max16 || directoryOffset >= max32 || directorySize >= max32 {
            let end64Offset = offset
            tail.le32(Signature.end64)
            tail.le64(44)
            tail.le16(45)
            tail.le16(45)
            tail.le32(0)
            tail.le32(0)
            tail.le64(UInt64(count))
            tail.le64(UInt64(count))
            tail.le64(directorySize)
            tail.le64(directoryOffset)
            tail.le32(Signature.locator64)
            tail.le32(0)
            tail.le64(end64Offset)
            tail.le32(1)
        }
        tail.le32(Signature.end)
        tail.le16(0)
        tail.le16(0)
        tail.le16(UInt16(min(count, max16)))
        tail.le16(UInt16(min(count, max16)))
        tail.le32(UInt32(min(directorySize, max32)))
        tail.le32(UInt32(min(directoryOffset, max32)))
        tail.le16(0)
        try write(tail)
        try handle.synchronize()
        try handle.close()
    }

    private func begin(_ name: String, size: UInt64, crc: UInt32) throws {
        let nameData = Data(name.utf8)
        let bigSize = size >= max32
        let bigOffset = offset >= max32
        let utf8Flag: UInt16 = 0x0800

        var localExtra = Data()
        if bigSize {
            localExtra.le16(1)
            localExtra.le16(16)
            localExtra.le64(size)
            localExtra.le64(size)
        }
        var header = Data()
        header.le32(Signature.local)
        header.le16(bigSize ? 45 : 20)
        header.le16(utf8Flag)
        header.le16(0)  // Stored.
        header.le16(time)
        header.le16(date)
        header.le32(crc)
        header.le32(UInt32(min(size, max32)))
        header.le32(UInt32(min(size, max32)))
        header.le16(UInt16(nameData.count))
        header.le16(UInt16(localExtra.count))
        header.append(nameData)
        header.append(localExtra)

        var fields = Data()
        if bigSize {
            fields.le64(size)
            fields.le64(size)
        }
        if bigOffset { fields.le64(offset) }
        var extra = Data()
        if !fields.isEmpty {
            extra.le16(1)
            extra.le16(UInt16(fields.count))
            extra.append(fields)
        }
        directory.le32(Signature.central)
        directory.le16(45)
        directory.le16(bigSize || bigOffset ? 45 : 20)
        directory.le16(utf8Flag)
        directory.le16(0)
        directory.le16(time)
        directory.le16(date)
        directory.le32(crc)
        directory.le32(UInt32(min(size, max32)))
        directory.le32(UInt32(min(size, max32)))
        directory.le16(UInt16(nameData.count))
        directory.le16(UInt16(extra.count))
        directory.le16(0)  // Comment.
        directory.le16(0)  // Disk.
        directory.le16(0)  // Internal attributes.
        directory.le32(0)  // External attributes.
        directory.le32(UInt32(min(offset, max32)))
        directory.append(nameData)
        directory.append(extra)

        count += 1
        try write(header)
    }

    private func write(_ data: Data) throws {
        try handle.write(contentsOf: data)
        offset += UInt64(data.count)
    }

    private func forEachChunk(of file: URL, _ body: (Data) throws -> Void) throws {
        let reader = try FileHandle(forReadingFrom: file)
        defer { try? reader.close() }
        while true {
            let more = try autoreleasepool { () -> Bool in
                guard let chunk = try reader.read(upToCount: chunkSize), !chunk.isEmpty else { return false }
                try body(chunk)
                return true
            }
            if !more { break }
        }
    }
}

// MARK: - Reading

/// Reads a zip through its central directory. The file is untrusted: every length is checked, and
/// names are only ever reported, never used as paths.
final class ZipReader {
    struct Entry {
        let name: String
        let method: Int
        let crc: UInt32
        let compressedSize: UInt64
        let size: UInt64
        let offset: UInt64
    }

    /// In the order they are stored in the file.
    private(set) var entries: [Entry] = []
    private let handle: FileHandle
    private let length: UInt64

    init(url: URL) throws {
        handle = try FileHandle(forReadingFrom: url)
        length = try handle.seekToEnd()
        entries = try readDirectory().sorted { $0.offset < $1.offset }
    }

    deinit { try? handle.close() }

    /// The whole of a small entry.
    func data(of entry: Entry, limit: Int) throws -> Data {
        guard entry.size <= UInt64(limit) else { throw ZipError.damaged }
        var all = Data()
        try stream(entry) { all.append($0) }
        return all
    }

    /// Writes an entry to a new file.
    func extract(_ entry: Entry, to url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let output = try FileHandle(forWritingTo: url)
        defer { try? output.close() }
        try stream(entry) { try output.write(contentsOf: $0) }
        try output.synchronize()
    }

    private func read(at offset: UInt64, count: Int) throws -> Data {
        guard offset <= length, UInt64(count) <= length - offset else { throw ZipError.damaged }
        try handle.seek(toOffset: offset)
        let data = try handle.read(upToCount: count) ?? Data()
        guard data.count == count else { throw ZipError.damaged }
        return data
    }

    private func readDirectory() throws -> [Entry] {
        // The end record is last, followed only by a comment of at most 64 KB.
        let tailSize = Int(min(length, 22 + 65_535))
        guard tailSize >= 22 else { throw ZipError.notZip }
        let tail = try read(at: length - UInt64(tailSize), count: tailSize)
        var found: Int?
        for start in stride(from: tail.count - 22, through: 0, by: -1) where try tail.u32(start) == Signature.end {
            found = start
            break
        }
        guard let end = found else { throw ZipError.notZip }

        var count = UInt64(try tail.u16(end + 10))
        var size = UInt64(try tail.u32(end + 12))
        var offset = UInt64(try tail.u32(end + 16))
        let endOffset = length - UInt64(tailSize) + UInt64(end)
        if endOffset >= 20 {
            let locator = try read(at: endOffset - 20, count: 20)
            if try locator.u32(0) == Signature.locator64 {
                let record = try read(at: locator.u64(8), count: 56)
                guard try record.u32(0) == Signature.end64 else { throw ZipError.damaged }
                count = try record.u64(32)
                size = try record.u64(40)
                offset = try record.u64(48)
            }
        }
        // A journal's directory is far smaller than this.
        guard size <= 64 << 20 else { throw ZipError.damaged }
        let directory = try read(at: offset, count: Int(size))

        var result: [Entry] = []
        var position = 0
        for _ in 0..<count {
            guard try directory.u32(position) == Signature.central else { throw ZipError.damaged }
            let method = try directory.u16(position + 10)
            let crc = try directory.u32(position + 16)
            var compressed = UInt64(try directory.u32(position + 20))
            var plain = UInt64(try directory.u32(position + 24))
            let nameLength = try directory.u16(position + 28)
            let extraLength = try directory.u16(position + 30)
            let commentLength = try directory.u16(position + 32)
            var local = UInt64(try directory.u32(position + 42))
            let nameStart = position + 46
            guard nameStart + nameLength + extraLength <= directory.count else { throw ZipError.damaged }
            let name = String(decoding: directory.dropFirst(nameStart).prefix(nameLength), as: UTF8.self)

            var extra = nameStart + nameLength
            let extraEnd = extra + extraLength
            while extra + 4 <= extraEnd {
                let id = try directory.u16(extra)
                let fieldLength = try directory.u16(extra + 2)
                if id == 1 {
                    // Only the values that did not fit are here, in this order.
                    var at = extra + 4
                    if plain == max32 { plain = try directory.u64(at); at += 8 }
                    if compressed == max32 { compressed = try directory.u64(at); at += 8 }
                    if local == max32 { local = try directory.u64(at) }
                }
                extra += 4 + fieldLength
            }
            result.append(Entry(name: name, method: method, crc: crc, compressedSize: compressed,
                                size: plain, offset: local))
            position = extraEnd + commentLength
        }
        return result
    }

    /// Hands the entry's bytes to `sink` and checks that they are what the directory promised.
    private func stream(_ entry: Entry, _ sink: @escaping (Data) throws -> Void) throws {
        let header = try read(at: entry.offset, count: 30)
        guard try header.u32(0) == Signature.local else { throw ZipError.damaged }
        var position = entry.offset + 30 + UInt64(try header.u16(26)) + UInt64(try header.u16(28))

        var crc: uLong = 0
        var written: UInt64 = 0
        let receive: (Data) throws -> Void = { data in
            written += UInt64(data.count)
            guard written <= entry.size else { throw ZipError.damaged }
            crc = checksum(crc, data)
            try sink(data)
        }
        let filter: OutputFilter?
        switch entry.method {
        case 0: filter = nil
        case 8: filter = try OutputFilter(.decompress, using: .zlib) { data in
            if let data { try receive(data) }
        }
        default: throw ZipError.damaged
        }

        var remaining = entry.compressedSize
        while remaining > 0 {
            try autoreleasepool {
                let count = Int(min(remaining, UInt64(chunkSize)))
                let chunk = try read(at: position, count: count)
                position += UInt64(count)
                remaining -= UInt64(count)
                if let filter { try filter.write(chunk) } else { try receive(chunk) }
            }
        }
        try filter?.finalize()
        guard written == entry.size, UInt32(crc) == entry.crc else { throw ZipError.damaged }
    }
}
