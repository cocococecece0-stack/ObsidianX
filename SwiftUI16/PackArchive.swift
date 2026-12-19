import Foundation
import zlib
import CryptoKit

struct PackIndex: Codable {
    struct File: Codable {
        let path:String
        let fileSize:Int
        let hashes:[String:String]
        let downloads:[String]
        let env:[String:String]?
    }
    let formatVersion:Int
    let game:String
    let name:String
    let dependencies:[String:String]
    let files:[File]

    static func parse(_ data:Data) throws -> Self {
        guard data.count <= 8<<20 else { throw StorageFailure.invalid }
        let v = try JSONDecoder().decode(Self.self,from:data)
        guard v.formatVersion == 1, v.game == "minecraft", v.dependencies["minecraft"] != nil,
              v.files.count <= 2048 else { throw StorageFailure.invalid }
        var total = 0, seen = Set<String>()
        for file in v.files {
            guard PackArchive.allowed(file.path), seen.insert(file.path.lowercased()).inserted,
                  (0...67108864).contains(file.fileSize),
                  file.hashes["sha512"]?.range(of:"^[a-fA-F0-9]{128}$",options:.regularExpression) != nil,
                  !file.downloads.isEmpty else { throw StorageFailure.invalid }
            total += file.fileSize
        }
        guard total <= 1<<30 else { throw StorageFailure.invalid }
        return v
    }
}

// Classic ZIP only. No untrusted paths reach FileManager before validation.
struct PackArchive {
    static let folders = ["mods","config","resourcepacks","shaderpacks"]
    static func safe(_ path:String) -> Bool {
        let parts = path.split(separator:"/",omittingEmptySubsequences:false)
        return !path.contains("\\") && !path.contains(":") && path.utf8.count < 1024 &&
            !path.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) &&
            parts.allSatisfy { !$0.isEmpty && !$0.hasPrefix(".") && $0.utf8.count <= 240 }
    }
    static func allowed(_ path:String) -> Bool {
        guard safe(path) else { return false }
        let parts = path.components(separatedBy:"/")
        guard parts.count >= 2, folders.contains(parts[0]) else { return false }
        if parts[0] == "config" { return true }
        if parts[0] == "mods" { return path.hasSuffix(".jar") || path.hasSuffix(".jar.disabled") }
        return true
    }
    private struct Entry { let start,length,count,method,crc:Int }
    private var entries = [String:Entry]()
    private let bytes:Data
    var paths:[String] { entries.keys.sorted() }
    init(_ file:URL,onlyTextures:Set<String>? = nil) throws {
        let data = try Data(contentsOf:file,options:.mappedIfSafe)
        guard (22...536870912).contains(data.count) else { throw StorageFailure.invalid }
        bytes = data
        func read(_ index:Int,_ length:Int = 4) throws -> Int {
            guard index >= 0,index <= data.count-length else { throw StorageFailure.invalid }
            return data[index..<(index+length)].reversed().reduce(0) { $0*256+Int($1) }
        }
        let tail = max(0,data.count-65557)..<data.count
        guard let end = data.range(of:Data([80,75,5,6]),options:.backwards,in:tail)?.lowerBound,
              try read(end+4) == 0, try read(end+20,2)+end+22 == data.count else { throw StorageFailure.invalid }
        let count = try read(end+10,2)
        var at = try read(end+16), total = 0, seen = Set<String>()
        guard count <= (onlyTextures == nil ? 8192 : 65534), try read(end+12)+at == end else { throw StorageFailure.invalid }
        for _ in 0..<count {
            guard try read(at)==0x02014b50, try read(at+8,2)&1==0, try read(at+38)>>28 != 10 else { throw StorageFailure.invalid }
            let n = try read(at+28,2), pos = try read(at+42), size = try read(at+24)
            let length = try read(at+20), method = try read(at+10,2)
            let next = try at+46+n+read(at+30,2)+read(at+32,2)
            guard next <= end,let name = String(data:data[(at+46)..<(at+46+n)],encoding:.utf8) else { throw StorageFailure.invalid }
            if let onlyTextures,!onlyTextures.contains(name) { at = next;continue }
            let start = try pos+30+read(pos+26,2)+read(pos+28,2)
            guard at+46+n<=end, try read(pos)==0x04034b50, start+length<=end,
                  Self.safe(name.hasSuffix("/") ? String(name.dropLast()) : name),
                  seen.insert(name.lowercased()).inserted,
                  size<=67108864, [0,8].contains(method) else { throw StorageFailure.invalid }
            total += size
            guard total <= 1<<30 else { throw StorageFailure.invalid }
            if !name.hasSuffix("/") { entries[name] = Entry(start:start,length:length,count:size,method:method,crc:try read(at+16)) }
            at = next
        }
        guard at==end else { throw StorageFailure.invalid }
    }
    func small(_ name:String) throws -> Data {
        guard let entry = entries[name],entry.count <= 1<<20 else { throw StorageFailure.invalid }
        return try read(name)
    }
    private static func checksum(_ data:Data) -> Int {
        data.withUnsafeBytes { Int(crc32(0,$0.bindMemory(to:Bytef.self).baseAddress,uInt($0.count))) }
    }
    func read(_ path:String) throws -> Data {
        guard let e = entries[path] else { throw StorageFailure.invalid }
        let source = bytes[e.start..<(e.start+e.length)]
        var output:Data
        if e.method==0 { output = Data(source) }
        else {
            var stream = z_stream()
            guard inflateInit2_(&stream,-15,ZLIB_VERSION,Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw StorageFailure.invalid }
            defer { inflateEnd(&stream) }
            output = Data(count:e.count+1)
            let status = source.withUnsafeBytes { (input:UnsafeRawBufferPointer) in
                output.withUnsafeMutableBytes { (target:UnsafeMutableRawBufferPointer) in
                    stream.next_in = UnsafeMutablePointer(mutating:input.bindMemory(to:Bytef.self).baseAddress)
                    stream.avail_in = uInt(input.count)
                    stream.next_out = target.bindMemory(to:Bytef.self).baseAddress
                    stream.avail_out = uInt(target.count)
                    return inflate(&stream,Z_FINISH)
                }
            }
            guard status == Z_STREAM_END, stream.total_out == e.count, stream.avail_in == 0 else { throw StorageFailure.invalid }
            output.count = e.count
        }
        guard output.count == e.count, Self.checksum(output)==e.crc else { throw StorageFailure.invalid }
        return output
    }
    static func save(_ root:URL,version:String,layout:Data?) throws -> URL {
        let fm = FileManager.default
        let file = fm.temporaryDirectory.appendingPathComponent("OX-"+UUID().uuidString+".zip")
        try Data().write(to:file,options:.withoutOverwriting)
        let handle = try FileHandle(forWritingTo:file)
        var completed = false
        defer { try? handle.close(); if !completed { try? fm.removeItem(at:file) } }
        var central = Data(), count = 0, offset = 0
        func add(_ name:String,_ data:Data) throws {
            guard count < 8192, data.count <= 67108864,offset+data.count < 535000000 else { throw StorageFailure.invalid }
            let n = Data(name.utf8)
            var header = Data()
            for x in [20,2048,0,0,33] { header.le(x,2) }
            header.le(checksum(data)); header.le(data.count); header.le(data.count)
            header.le(n.count,2); header.le(0,2)
            var local = Data()
            local.le(0x04034b50); local.append(header); local.append(n)
            try handle.write(contentsOf:local); try handle.write(contentsOf:data)
            central.le(0x02014b50); central.le(20,2); central.append(header)
            central.append(Data(count:10)); central.le(offset); central.append(n)
            count += 1; offset += local.count+data.count
        }
        try add("obsidianx.json", JSONEncoder().encode(["version":version]))
        if let layout { try add("OX-"+UUID().uuidString+".json",layout) }
        for folder in folders {
            let dir = try ShelfStorage.child(root,folder)
            if !fm.fileExists(atPath:dir.path) { continue }
            _ = try ShelfStorage.size(dir)
            var failed = false
            guard let list = fm.enumerator(at:dir,includingPropertiesForKeys:[.isRegularFileKey],options:.skipsHiddenFiles,errorHandler:{_,_ in failed=true;return false}) else { throw StorageFailure.invalid }
            for case let url as URL in list {
                guard try url.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true else { continue }
                let name = String(url.path.dropFirst(root.path.count+1))
                if allowed(name) { try add(name,Data(contentsOf:InstanceFiles.checked(url),options:.mappedIfSafe)) }
            }
            if failed { throw StorageFailure.invalid }
        }
        var end = Data()
        end.le(0x06054b50); end.le(0); end.le(count,2); end.le(count,2)
        end.le(central.count); end.le(offset); end.le(0,2)
        try handle.write(contentsOf:central); try handle.write(contentsOf:end)
        try handle.close()
        completed=true
        return file
    }
}
private extension Data {
    mutating func le(_ value:Int,_ length:Int=4) {
        for i in 0..<length { append(UInt8(truncatingIfNeeded:value>>(8*i))) }
    }
}
