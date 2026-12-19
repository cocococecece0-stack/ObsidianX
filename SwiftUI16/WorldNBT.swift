import Foundation
import zlib

// Only rewrite Data.LevelName. Preserve unknown tags and original modified UTF-8 bytes.
struct WorldNBT {
    static let limit = 8 << 20
    private var cursor = 0
    private var remaining = 300_000
    private var name: Range<Int>?
    private(set) var mode: Int?
    private let bytes: Data

    static func gzip(_ source: Data, encode: Bool) throws -> Data {
        guard !source.isEmpty, source.count <= limit else { throw StorageFailure.invalid }
        var stream = z_stream()
        let size = Int32(MemoryLayout<z_stream>.size)
        let result = encode
            ? deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, 31, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, size)
            : inflateInit2_(&stream, 31, ZLIB_VERSION, size)
        guard result == Z_OK else { throw StorageFailure.invalid }
        defer { if encode { deflateEnd(&stream) } else { inflateEnd(&stream) } }
        var output = Data(count:limit)
        let status = source.withUnsafeBytes { (input:UnsafeRawBufferPointer) in
            output.withUnsafeMutableBytes { (target:UnsafeMutableRawBufferPointer) in
                stream.next_in = UnsafeMutablePointer(mutating:input.bindMemory(to:Bytef.self).baseAddress)
                stream.avail_in = uInt(input.count)
                stream.next_out = target.bindMemory(to:Bytef.self).baseAddress
                stream.avail_out = uInt(target.count)
                return encode ? deflate(&stream,Z_FINISH) : inflate(&stream,Z_FINISH)
            }
        }
        guard status == Z_STREAM_END, stream.avail_in == 0 else { throw StorageFailure.invalid }
        output.count = Int(stream.total_out)
        return output
    }

    init(_ compressed:Data) throws {
        bytes = try Self.gzip(compressed,encode:false)
        guard try number(1)==10 else { throw StorageFailure.invalid }
        _ = try string()
        try visit(10,depth:0,data:false)
        guard cursor == bytes.count else { throw StorageFailure.invalid }
    }
    static func read(_ folder:URL) throws -> Data {
        let file = try ShelfStorage.child(folder,"level.dat")
        guard try file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true else { throw StorageFailure.invalid }
        let handle = try FileHandle(forReadingFrom:file)
        defer { try? handle.close() }
        let input = try handle.read(upToCount:limit+1) ?? Data()
        guard input.count <= limit else { throw StorageFailure.invalid }
        return input
    }
    private mutating func take(_ count:Int) throws -> Range<Int> {
        guard count >= 0, count <= bytes.count-cursor else { throw StorageFailure.invalid }
        defer { cursor += count }
        return cursor..<(cursor+count)
    }
    private mutating func number(_ length:Int) throws -> Int {
        let span = try take(length)
        return bytes[span].reduce(0) { ($0 << 8) | Int($1) }
    }
    private mutating func string() throws -> String {
        let count = try number(2)
        let span = try take(count)
        return String(decoding:bytes[span],as:UTF8.self)
    }
    private mutating func visit(_ type:Int,depth:Int,data:Bool) throws {
        remaining -= 1
        guard depth <= 64, remaining >= 0 else { throw StorageFailure.invalid }
        switch type {
        case 1...6: _ = try take([0,1,2,4,8,4,8][type])
        case 7,11,12:
            let n = try number(4)
            _ = try take(n * (type == 7 ? 1 : type == 11 ? 4 : 8))
        case 8: _ = try string()
        case 9:
            let element = try number(1), count = try number(4)
            guard count <= remaining, element <= 12 else { throw StorageFailure.invalid }
            for _ in 0..<count { try visit(element,depth:depth+1,data:false) }
        case 10:
            while true {
                let kind = try number(1)
                if kind == 0 { break }
                let key = try string()
                if data && key == "GameType" && kind == 3 { mode = try number(4) }
                else if data && key == "LevelName" && kind == 8 {
                    guard name == nil else { throw StorageFailure.invalid }
                    let start = cursor
                    _ = try string()
                    name = start..<cursor
                } else { try visit(kind,depth:depth+1,data:depth == 0 && key == "Data") }
            }
        default: throw StorageFailure.invalid
        }
    }
    func renamed(_ title:String) throws -> Data {
        guard let name, !title.isEmpty else { throw StorageFailure.invalid }
        var text = Data()
        for c in title.utf16 {
            if c > 0 && c < 128 { text.append(UInt8(c)) }
            else {
                if c >= 2048 {
                    text.append(UInt8(224 | (c >> 12)))
                    text.append(UInt8(128 | ((c >> 6) & 63)))
                } else { text.append(UInt8(192 | (c >> 6))) }
                text.append(UInt8(128 | (c & 63)))
            }
        }
        guard text.count <= 65535 else { throw StorageFailure.invalid }
        var updated = bytes
        updated.replaceSubrange(name,with:Data([UInt8(text.count>>8),UInt8(text.count&255)])+text)
        return try Self.gzip(updated,encode:true)
    }
}
