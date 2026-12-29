import Compression
import Foundation

/// Reads and writes ZIP files without running a tool: a reader that trusts
/// nothing in the file, and a writer that stays within what it reads.
public struct ZipArchive {
    public struct Limits: Equatable, Sendable {
        public let entries: Int
        public let unpackedBytes: Int

        public init(entries: Int, unpackedBytes: Int) {
            self.entries = entries
            self.unpackedBytes = unpackedBytes
        }
    }

    public enum Refusal: Error, Equatable {
        case malformed
        case zip64
        case tooManyEntries
        case tooLarge
        case duplicate(String)
        case encrypted
        case compressionMethod(String)
        case link(String)
        case unsafePath(String)
        case damaged(String, Damage)

        public enum Damage: Equatable, Sendable { case checksum, noData, size }
    }

    public enum Content {
        case data(Data)
        case file(URL)
    }

    public struct Source {
        public let path: String
        public let content: Content

        public init(path: String, content: Content) {
            self.path = path
            self.content = content
        }
    }

    /// Unpacks into `directory` and returns the paths of the files written,
    /// as components. `skips` leaves an entry out by its components.
    @discardableResult
    public static func unpack(_ archive: Data, into directory: URL, limits: Limits,
                              skips: ([String]) -> Bool = { _ in false }) throws -> [[String]] {
        try archive.withUnsafeBytes { try unpack(Bytes(buffer: $0), into: directory, limits: limits, skips: skips) }
    }

    private static func unpack(_ bytes: Bytes, into directory: URL, limits: Limits,
                               skips: ([String]) -> Bool) throws -> [[String]] {
        let entries = try centralDirectory(of: bytes, limits: limits)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // APFS ignores case and Unicode normalization by default, so names
        // that differ only in those would be one file on disk.
        var written = Set<String>()
        var total = 0
        var paths: [[String]] = []
        for entry in entries {
            let components = try pathComponents(of: entry.name)
            if skips(components) { continue }
            let key = components.joined(separator: "/").precomposedStringWithCanonicalMapping
                .folding(options: [.caseInsensitive], locale: nil)
            guard written.insert(key).inserted else { throw Refusal.duplicate(entry.name) }
            paths.append(components)
            let destination = components.reduce(directory) { $0.appendingPathComponent($1) }
            if entry.isDirectory {
                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                continue
            }
            total += entry.uncompressedSize
            guard total <= limits.unpackedBytes else { throw Refusal.tooLarge }
            let contents = try data(of: entry, in: bytes)
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try contents.write(to: destination, options: .withoutOverwriting)
        }
        return paths
    }

    private struct Bytes {
        let buffer: UnsafeRawBufferPointer
        var count: Int { buffer.count }

        func u16(_ offset: Int) throws -> UInt16 {
            guard offset >= 0, offset + 2 <= count else { throw Refusal.malformed }
            return UInt16(buffer[offset]) | UInt16(buffer[offset + 1]) << 8
        }

        func u32(_ offset: Int) throws -> UInt32 {
            guard offset >= 0, offset + 4 <= count else { throw Refusal.malformed }
            return (0..<4).reduce(UInt32(0)) { $0 | UInt32(buffer[offset + $1]) << (8 * UInt32($1)) }
        }

        func slice(_ start: Int, _ length: Int) throws -> UnsafeRawBufferPointer {
            guard start >= 0, length >= 0, start + length <= count else { throw Refusal.malformed }
            return UnsafeRawBufferPointer(rebasing: buffer[start..<(start + length)])
        }
    }

    private struct Entry {
        let name: String
        let method: UInt16
        let crc: UInt32
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
        var isDirectory: Bool { name.hasSuffix("/") }
    }

    private static func centralDirectory(of bytes: Bytes, limits: Limits) throws -> [Entry] {
        // The end record sits in the last 22 bytes plus a comment of at most 64 KiB.
        guard bytes.count >= 22 else { throw Refusal.malformed }
        var end: Int?
        var offset = bytes.count - 22
        while offset >= max(0, bytes.count - 22 - 0xFFFF) {
            if try bytes.u32(offset) == 0x0605_4B50 { end = offset; break }
            offset -= 1
        }
        guard let end else { throw Refusal.malformed }
        let count = Int(try bytes.u16(end + 10))
        let size = Int(try bytes.u32(end + 12))
        let start = Int(try bytes.u32(end + 16))
        guard count != 0xFFFF, size != 0xFFFF_FFFF, start != 0xFFFF_FFFF else {
            throw Refusal.zip64
        }
        guard count <= limits.entries else {
            throw Refusal.tooManyEntries
        }
        guard start + size <= end else { throw Refusal.malformed }
        var entries: [Entry] = []
        var cursor = start
        for _ in 0..<count {
            guard try bytes.u32(cursor) == 0x0201_4B50 else { throw Refusal.malformed }
            let madeBy = try bytes.u16(cursor + 4) >> 8
            let flags = try bytes.u16(cursor + 8)
            let method = try bytes.u16(cursor + 10)
            let crc = try bytes.u32(cursor + 16)
            let compressed = Int(try bytes.u32(cursor + 20))
            let uncompressed = Int(try bytes.u32(cursor + 24))
            let nameLength = Int(try bytes.u16(cursor + 28))
            let extraLength = Int(try bytes.u16(cursor + 30))
            let commentLength = Int(try bytes.u16(cursor + 32))
            let attributes = try bytes.u32(cursor + 38)
            let local = Int(try bytes.u32(cursor + 42))
            guard let name = String(bytes: try bytes.slice(cursor + 46, nameLength), encoding: .utf8) else {
                throw Refusal.malformed
            }
            guard flags & 0x1 == 0 else { throw Refusal.encrypted }
            guard method == 0 || method == 8 else {
                throw Refusal.compressionMethod(name)
            }
            // Unix (3) and OS X (19) hosts record the file type in the high
            // half of the attributes.
            if madeBy == 3 || madeBy == 19 {
                let type = (attributes >> 16) & 0o170000
                guard type == 0 || type == 0o100000 || type == 0o040000 else {
                    throw Refusal.link(name)
                }
            }
            entries.append(Entry(name: name, method: method, crc: crc, compressedSize: compressed,
                                 uncompressedSize: uncompressed, localHeaderOffset: local))
            cursor += 46 + nameLength + extraLength + commentLength
        }
        return entries
    }

    private static func pathComponents(of name: String) throws -> [String] {
        guard !name.hasPrefix("/"), !name.contains("\\"), !name.contains("\0") else {
            throw Refusal.unsafePath(name)
        }
        let trimmed = name.hasSuffix("/") ? String(name.dropLast()) : name
        let components = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !components.isEmpty, components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw Refusal.unsafePath(name)
        }
        return components
    }

    private static func data(of entry: Entry, in bytes: Bytes) throws -> Data {
        let header = entry.localHeaderOffset
        guard try bytes.u32(header) == 0x0403_4B50 else { throw Refusal.malformed }
        let start = header + 30 + Int(try bytes.u16(header + 26)) + Int(try bytes.u16(header + 28))
        let source = try bytes.slice(start, entry.compressedSize)
        let output: Data
        switch entry.method {
        case 0:
            guard entry.compressedSize == entry.uncompressedSize else { throw Refusal.malformed }
            output = Data(source)
        default:
            output = try inflate(source, expected: entry.uncompressedSize, name: entry.name)
        }
        guard output.withUnsafeBytes(crc32) == entry.crc else {
            throw Refusal.damaged(entry.name, .checksum)
        }
        return output
    }

    private static func inflate(_ source: UnsafeRawBufferPointer, expected: Int, name: String) throws -> Data {
        guard expected > 0 else { return Data() }
        guard let input = source.baseAddress, !source.isEmpty else {
            throw Refusal.damaged(name, .noData)
        }
        // One spare byte tells an entry larger than it declares from an exact fit.
        var output = Data(count: expected + 1)
        let written = output.withUnsafeMutableBytes { buffer in
            compression_decode_buffer(buffer.bindMemory(to: UInt8.self).baseAddress!, buffer.count,
                                      input.assumingMemoryBound(to: UInt8.self), source.count, nil, COMPRESSION_ZLIB)
        }
        guard written == expected else {
            throw Refusal.damaged(name, .size)
        }
        output.removeLast()
        return output
    }

    private static let crcTable: [UInt32] = (0..<256).map { index -> UInt32 in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
    }

    static func crc32(_ bytes: UnsafeRawBufferPointer) -> UInt32 {
        ~bytes.reduce(UInt32.max) { crcTable[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }

    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        bytes.withUnsafeBytes(crc32)
    }

    /// Writes `sources` in order. Every path must be one the reader accepts.
    public static func write(_ sources: [Source], to url: URL, limits: Limits) throws {
        guard sources.count <= min(limits.entries, 0xFFFE) else { throw Refusal.tooManyEntries }
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let output = try FileHandle(forWritingTo: url)
        defer { try? output.close() }
        var directory = Data()
        var offset = 0
        var total = 0
        for source in sources {
            _ = try pathComponents(of: source.path)
            let contents: Data
            switch source.content {
            case .data(let data): contents = data
            case .file(let file): contents = try Data(contentsOf: file)
            }
            total += contents.count
            guard total <= limits.unpackedBytes else { throw Refusal.tooLarge }
            let packed = deflate(contents)
            let stored = packed ?? contents
            let name = Data(source.path.utf8)
            guard name.count <= 0xFFFF, contents.count < 0xFFFF_FFFF else { throw Refusal.tooLarge }
            var shared = Data()
            // UTF-8 names; the date is 1 January 1980, the earliest ZIP knows.
            for value in [UInt16(20), 0x0800, packed == nil ? 0 : 8, 0, 0x0021] { shared.append(value) }
            shared.append(contents.withUnsafeBytes(crc32))
            shared.append(UInt32(stored.count))
            shared.append(UInt32(contents.count))
            shared.append(UInt16(name.count))
            shared.append(UInt16(0))
            var header = Data()
            header.append(UInt32(0x0403_4B50))
            header += shared + name
            directory.append(UInt32(0x0201_4B50))
            directory.append(UInt16(3 << 8 | 20))
            directory += shared
            for _ in 0..<3 { directory.append(UInt16(0)) }
            directory.append(UInt32(0o100644) << 16)
            directory.append(UInt32(offset))
            directory += name
            try output.write(contentsOf: header)
            try output.write(contentsOf: stored)
            offset += header.count + stored.count
            guard offset + directory.count < 0xFFFF_FFFF else { throw Refusal.tooLarge }
        }
        var end = Data()
        end.append(UInt32(0x0605_4B50))
        for value in [UInt16(0), 0, UInt16(sources.count), UInt16(sources.count)] { end.append(value) }
        end.append(UInt32(directory.count))
        end.append(UInt32(offset))
        end.append(UInt16(0))
        try output.write(contentsOf: directory)
        try output.write(contentsOf: end)
    }

    /// Nil when deflating saves nothing.
    private static func deflate(_ contents: Data) -> Data? {
        guard contents.count > 1 else { return nil }
        var output = Data(count: contents.count - 1)
        let written = output.withUnsafeMutableBytes { target in
            contents.withUnsafeBytes { source in
                compression_encode_buffer(target.bindMemory(to: UInt8.self).baseAddress!, target.count,
                                          source.bindMemory(to: UInt8.self).baseAddress!, source.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        return written > 0 ? output.prefix(written) : nil
    }
}

private extension Data {
    mutating func append<Value: FixedWidthInteger>(_ value: Value) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
