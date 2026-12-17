import Foundation

enum JavaMajor: Int, CaseIterable, Sendable {
    case eight = 8, seventeen = 17, twentyOne = 21
}

enum PowerProfile: String, CaseIterable, Sendable {
    case battery = "Батарея", balanced = "Баланс", maximum = "Максимум"
    var fps: Int { self == .battery ? 30 : (self == .balanced ? 60 : 120) }
}

enum Heat: Int, Comparable, Sendable {
    case nominal, fair, serious, critical
    static func < (lhs: Heat, rhs: Heat) -> Bool { lhs.rawValue < rhs.rawValue }

    func recommendation(for selected: PowerProfile) -> PowerProfile {
        switch self {
        case .nominal: return selected
        case .fair: return selected == .maximum ? .balanced : selected
        case .serious, .critical: return .battery
        }
    }
}

enum ExecutionMode: Sendable {
    case verifiedJIT, interpreterTest
}

struct LaunchPolicy {
    let heapMiB: Int
    let arguments: [String]

    func capped(at limit: Int) -> Self {
        guard limit >= 512, limit < heapMiB else { return self }
        let heap = limit / 64 * 64
        return Self(heapMiB: heap, arguments: arguments.map {
            if $0.hasPrefix("-Xmx") { return "-Xmx\(heap)m" }
            if heap < 1024 && $0 == "-XX:+UseG1GC" { return "-XX:+UseSerialGC" }
            return $0
        })
    }

    static func calculate(physical: Int, available: Int, java: JavaMajor,
                          profile: PowerProfile, heat: Heat, mode: ExecutionMode) -> Self? {
        guard heat != .critical, physical > 0, available > 0 else { return nil }
        let reserve = physical >= 5500 ? 1024 : 768
        let cap = profile == .battery ? 1536 : (profile == .balanced ? 2560 : 4096)
        let heap = min(physical / 3, available / 2, available - reserve, cap) / 64 * 64
        guard heap >= 512 else { return nil }
        let serial = heap < 1024 || profile == .battery || mode == .interpreterTest
        var flags = ["-Xms256m", "-Xmx\(heap)m", serial ? "-XX:+UseSerialGC" : "-XX:+UseG1GC"]
        if mode == .interpreterTest { flags.append("-Xint") }
        if java != .eight {
            flags.append("-XX:ActiveProcessorCount=\(profile == .maximum ? 4 : 2)")
        }
        return Self(heapMiB: heap, arguments: flags)
    }
}

enum JITProvider: String, CaseIterable {
    case stikdebug, sidestore, altstore

    func link(bundleID: String, pid: Int32, useUniversalScript: Bool) -> URL? {
        guard !bundleID.isEmpty, pid > 0 else { return nil }
        guard self == .stikdebug else { return URL(string: "\(rawValue)://") }
        var url = URLComponents()
        url.scheme = rawValue
        url.host = "enable-jit"
        url.queryItems = [
            URLQueryItem(name: "bundle-id", value: bundleID),
            URLQueryItem(name: "pid", value: String(pid))
        ]
        if useUniversalScript {
            url.queryItems?.append(URLQueryItem(name: "script-name", value: "universal.js"))
        }
        return url.url
    }
}
