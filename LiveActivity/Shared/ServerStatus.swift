import Foundation
import Network
import dnssd

struct JavaStatus:Decodable {
    struct Version:Decodable { let name:String;let protocolID:Int
        enum CodingKeys:String,CodingKey { case name,protocolID = "protocol" }
    }
    struct Players:Decodable { let online,max:Int }
    let version:Version
    let players:Players?
    let favicon:String?
    let description:Message?
    struct Message:Decodable {
        let text:String,color:String?,extra:[Message]
        enum CodingKeys:CodingKey { case text,color,extra }
        init(from decoder:Decoder) throws {
            let single = try decoder.singleValueContainer()
            if let s = try? single.decode(String.self) { text = s;color = nil;extra = [] }
            else if var list = try? decoder.unkeyedContainer() {
                var parts = [Message]()
                while !list.isAtEnd { parts.append(try list.decode(Message.self)) }
                text = "";color = nil;extra = parts
            } else {
                let d = try decoder.container(keyedBy:CodingKeys.self)
                text = try d.decodeIfPresent(String.self,forKey:.text) ?? ""
                color = try d.decodeIfPresent(String.self,forKey:.color)
                extra = try d.decodeIfPresent([Message].self,forKey:.extra) ?? []
            }
        }
    }
    static func protocolFor(_ game:String) -> Int? {
        let groups = [["1.20","1.20.1"],["1.20.2"],["1.20.3","1.20.4"],["1.20.5","1.20.6"],["1.21","1.21.1"],["1.21.2","1.21.3"],["1.21.4"],["1.21.5"],["1.21.6"],["1.21.7","1.21.8"],["1.21.9","1.21.10"],["1.21.11"]]
        return groups.firstIndex(where:{$0.contains(game)}).map{763+$0}
    }
    var count:String { players.map{"\($0.online) / \($0.max)"} ?? "—" }
}
struct MinecraftSRV {
    let priority,weight:Int
    let host:String,port:UInt16
    init?(_ bytes:[UInt8]) {
        guard (7...261).contains(bytes.count),bytes.last == 0 else { return nil }
        func pair(_ i:Int) -> Int { Int(bytes[i])*256+Int(bytes[i+1]) }
        priority = pair(0);weight = pair(2);port = UInt16(pair(4))
        var labels = [String](),i = 6
        while i < bytes.count-1 {
            let n = Int(bytes[i]);i += 1
            guard (1...63).contains(n),i+n < bytes.count,
                  let part = String(bytes:bytes[i..<(i+n)],encoding:.ascii),
                  part.first != "-",part.last != "-",
                  part.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return nil }
            labels.append(part);i += n
        }
        host = labels.joined(separator:".")
        guard host.isEmpty || port > 0 else { return nil }
    }
    static func choose(_ records:[Self]) -> Self? {
        guard let best = records.map(\.priority).min() else { return nil }
        let pool = records.filter { $0.priority == best }
        let total = pool.reduce(0){$0+$1.weight}
        if total == 0 { return pool.randomElement() }
        var draw = Int.random(in:0..<total)
        for r in pool { draw -= r.weight;if draw < 0 { return r } }
        return nil
    }
}

final class StatusClient {
    private var channel:NWConnection?
    private let queue = DispatchQueue(label:"dev.obsidianx.status")
    private var buffer = Data()
    private var response:JavaStatus?
    private var began:TimeInterval = 0
    private var finish:((JavaStatus?,Int)->Void)?
    static func varint(_ value:Int) -> Data {
        var v = UInt32(truncatingIfNeeded:value),result = Data()
        repeat { result.append(UInt8(v & 127) | (v > 127 ? 128 : 0));v >>= 7 } while v != 0
        return result
    }
    static func number(_ bytes:Data,_ cursor:inout Int) throws -> Int? {
        var value = 0
        for i in 0..<5 {
            guard cursor < bytes.count else { return nil }
            let byte = bytes[cursor];cursor += 1
            value |= Int(byte & 127) << (i*7)
            if byte < 128 { return value }
        }
        throw URLError(.cannotParseResponse)
    }
    private var dns:DNSServiceRef?
    private var records = [MinecraftSRV]()
    private var address = "",gameVersion = ""
    private var originalPort:UInt16 = 25565
    private var destinations = [(String,UInt16)]()

    func cancel() { queue.async { self.end(nil) } }
    private func closeDNS() {
        if let dns { DNSServiceRefDeallocate(dns);self.dns = nil }
    }
    private func end(_ result:JavaStatus?,pong:Bool = false) {
        let elapsed = !pong ? -1 : Int((ProcessInfo.processInfo.systemUptime-began)*1000)
        let callback = finish;finish = nil
        closeDNS()
        channel?.cancel();channel = nil
        DispatchQueue.main.async { callback?(result,elapsed) }
    }
    func start(host:String,port:UInt16,game:String,resolveSRV:Bool = true,completion:@escaping(JavaStatus?,Int)->Void) {
        queue.async {
            self.finish = completion
            guard !host.isEmpty,host.utf8.count<=255,port>0 else { self.end(nil);return }
            self.address = host;self.originalPort = port;self.gameVersion = game
            guard resolveSRV,port == 25565,IPv4Address(host) == nil,IPv6Address(host) == nil else { self.resolved();return }
            let name = "_minecraft._tcp."+host+(host.hasSuffix(".") ? "" : ".")
            let result = DNSServiceQueryRecord(&self.dns,0,0,name,33,1,{ _,flags,_,err,_,_,_,len,raw,_,ctx in
                guard let ctx else { return }
                let client = Unmanaged<StatusClient>.fromOpaque(ctx).takeUnretainedValue()
                if err == 0,flags & UInt32(kDNSServiceFlagsAdd) != 0,let raw,len <= 261,
                   let srv = MinecraftSRV(Array(UnsafeRawBufferPointer(start:raw,count:Int(len)))) {
                    client.records.append(srv)
                }
                if err != 0 || flags & UInt32(kDNSServiceFlagsMoreComing) == 0 { client.resolved() }
            },Unmanaged.passUnretained(self).toOpaque())
            guard result == 0,let ref = self.dns,DNSServiceSetDispatchQueue(ref,self.queue) == 0 else { self.resolved();return }
            // Retain callback context until deallocation on this same serial queue.
            self.queue.asyncAfter(deadline:.now()+2) { if self.dns != nil { self.resolved() } }
        }
    }
    private func resolved() {
        closeDNS()
        guard finish != nil else { return }
        if let srv = MinecraftSRV.choose(records) {
            guard !srv.host.isEmpty else { end(nil);return }
            destinations = [(srv.host,srv.port),(srv.host,srv.port)]
        } else { destinations = [(address,originalPort),(address,originalPort)] }
        connect()
    }
    private func retry() {
        if let response { end(response);return } // Some proxies close after the status packet.
        channel?.cancel();channel = nil
        guard !destinations.isEmpty else { end(nil);return }
        queue.asyncAfter(deadline:.now()+0.2) { self.connect() }
    }
    private func connect() {
        guard finish != nil,!destinations.isEmpty else { return }
        response = nil;buffer = Data()
        let (host,port) = destinations.removeFirst()
        guard let p = NWEndpoint.Port(rawValue:port) else { end(nil);return }
        let c = NWConnection(host:NWEndpoint.Host(host),port:p,using:.tcp)
        channel = c
        c.stateUpdateHandler = { [weak self,weak c] state in
            guard let self,let c,self.channel === c else { return }
            switch state {
            case .ready:
                // Keep the user-facing host for virtual-host routing, even over SRV.
                var packet = Data([0])+Self.varint(JavaStatus.protocolFor(self.gameVersion) ?? -1)+Self.varint(self.address.utf8.count)
                packet.append(Data(self.address.utf8))
                packet.append(contentsOf:[UInt8(self.originalPort>>8),UInt8(self.originalPort&255),1])
                c.send(content:Self.varint(packet.count)+packet+Data([1,0]),completion:.contentProcessed{ err in
                    guard self.channel === c else { return }
                    if err != nil { self.retry() } else { self.next() }
                })
            case .failed: self.retry()
            default: break
            }
        }
        c.start(queue:queue)
        queue.asyncAfter(deadline:.now()+6) { if self.channel === c { self.retry() } }
    }
    private func next() {
        guard let c = channel else { return }
        c.receive(minimumIncompleteLength:1,maximumLength:32768) { data,_,closed,error in
            guard self.channel === c else { return }
            guard let data,!data.isEmpty,error == nil else { self.retry();return }
            self.buffer.append(data)
            do {
                var i = 0
                if let length = try Self.number(self.buffer,&i) {
                    guard (1...131072).contains(length) else { throw URLError(.badServerResponse) }
                    if self.buffer.count >= length+i {
                        let end = i+length
                        let id = self.buffer[i];i += 1
                        if let status = self.response {
                            guard length == 9,id == 1,self.buffer[i..<end].elementsEqual(0...7) else { throw URLError(.badServerResponse) }
                            self.end(status,pong:true);return
                        }
                        guard id == 0,let size = try Self.number(self.buffer,&i),size+i == end else { throw URLError(.badServerResponse) }
                        self.response = try JSONDecoder().decode(JavaStatus.self,from:self.buffer[i..<end])
                        self.buffer = Data()
                        self.began = ProcessInfo.processInfo.systemUptime
                        self.channel?.send(content:Data([9,1,0,1,2,3,4,5,6,7]),completion:.contentProcessed{ err in
                            guard self.channel === c else { return }
                            if err == nil { self.next() } else { self.retry() }
                        })
                        return
                    }
                }
                if closed { self.retry() } else { self.next() }
            } catch { self.retry() }
        }
    }
}

enum LauncherGroup {
    static let name = "group.dev.obsidianx.play"
    static var shared:UserDefaults? {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:name) != nil else { return nil }
        return UserDefaults(suiteName:name)
    }
}
