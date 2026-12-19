import Foundation
import Network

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
    func cancel() { queue.async { self.end(nil) } }
    private func end(_ result:JavaStatus?) {
        let elapsed = Int((ProcessInfo.processInfo.systemUptime-began)*1000)
        let callback = finish;finish = nil
        channel?.cancel();channel = nil
        DispatchQueue.main.async { callback?(result,elapsed) }
    }
    func start(host:String,port:UInt16,game:String,completion:@escaping(JavaStatus?,Int)->Void) {
        queue.async {
            self.finish = completion
            guard host.utf8.count<=255,port>0,let p = NWEndpoint.Port(rawValue:port) else { self.end(nil);return }
            let c = NWConnection(host:NWEndpoint.Host(host),port:p,using:.tcp)
            self.channel = c
            c.stateUpdateHandler = { [weak self] state in
                guard let self,let c = self.channel else { return }
                switch state {
                case .ready:
                    var packet = Data([0])+Self.varint(JavaStatus.protocolFor(game) ?? -1)+Self.varint(host.utf8.count)
                    packet.append(Data(host.utf8));packet.append(contentsOf:[UInt8(port>>8),UInt8(port&255),1])
                    c.send(content:Self.varint(packet.count)+packet+Data([1,0]),completion:.contentProcessed{ err in
                        if err != nil { self.end(nil) } else { self.next() }
                    })
                case .failed: self.end(nil)
                default: break
                }
            }
            c.start(queue:self.queue)
            self.queue.asyncAfter(deadline:.now()+6) { if self.channel != nil { self.end(nil) } }
        }
    }
    private func next() {
        channel?.receive(minimumIncompleteLength:1,maximumLength:32768) { data,_,closed,error in
            guard let data,!data.isEmpty,error == nil else { self.end(nil);return }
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
                            self.end(status);return
                        }
                        guard id == 0,let size = try Self.number(self.buffer,&i),size+i == end else { throw URLError(.badServerResponse) }
                        self.response = try JSONDecoder().decode(JavaStatus.self,from:self.buffer[i..<end])
                        self.buffer = Data()
                        self.began = ProcessInfo.processInfo.systemUptime
                        self.channel?.send(content:Data([9,1,0,1,2,3,4,5,6,7]),completion:.contentProcessed{ err in
                            if err == nil { self.next() } else { self.end(nil) }
                        })
                        return
                    }
                }
                if closed { self.end(nil) } else { self.next() }
            } catch { self.end(nil) }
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
