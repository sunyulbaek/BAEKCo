import Foundation

let APP = "BAEKCo"
let CREDIT = "© 2027 BAEKCODE (백코드) · Developed by Sunyul Baek"
let HOME = FileManager.default.homeDirectoryForCurrentUser
let SUPPORT: URL = {
    let u = HOME.appendingPathComponent("Library/Application Support/BAEKCo")
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}()
let LOGFILE = HOME.appendingPathComponent("Library/Logs/BAEKCo.log")

enum Shell {
    static let env: [String: String] = {
        var e = ProcessInfo.processInfo.environment
        e["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (e["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        if e["LANG"] == nil { e["LANG"] = "ko_KR.UTF-8" }
        if let p = Bundle.main.path(forResource: "tiger", ofType: "png") { e["SCRCPY_ICON_PATH"] = p }
        return e
    }()
    static func find(_ tool: String) -> String? {
        ([ProcessInfo.processInfo.environment["BAEKCO_TOOLS"].map { $0 + "/" }].compactMap { $0 } +   // 시험용 가짜 도구
         ["/opt/homebrew/bin/", "/usr/local/bin/", "/usr/bin/", "/sbin/", "/usr/sbin/"]).map { $0 + tool }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    static func make(_ tool: String, _ args: [String]) -> Process? {
        guard let path = tool.hasPrefix("/") ? tool : find(tool) else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args; p.environment = env
        p.standardInput = FileHandle.nullDevice
        return p
    }
    /// 끝날 때까지 기다린다(백그라운드 큐에서만). 제한 시간이 지나면 끝낸다.
    @discardableResult
    static func run(_ tool: String, _ args: [String], timeout: Double = 8, extra: [String: String] = [:]) -> (out: String, ok: Bool) {
        guard let p = make(tool, args) else { return ("", false) }
        if !extra.isEmpty { p.environment = env.merging(extra) { $1 } }
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { return ("", false) }
        let kill = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: kill)
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit(); kill.cancel()
        return (String(decoding: d, as: UTF8.self), p.terminationStatus == 0)
    }
}

private let logQ = DispatchQueue(label: "log")
func dlog(_ s: String) {
    logQ.async {
        let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm:ss"
        let line = Data("\(f.string(from: Date())) \(s)\n".utf8)
        if let h = try? FileHandle(forWritingTo: LOGFILE) { h.seekToEndOfFile(); h.write(line); try? h.close() }
        else { try? line.write(to: LOGFILE) }
    }
}

/// 이 맥의 네트워크 주소
enum Net {
    struct Addr: Hashable { let name: String, ip: String, mask: UInt32, raw: UInt32 }
    static func addresses() -> [Addr] {
        var head: UnsafeMutablePointer<ifaddrs>?; var out: [Addr] = []
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var p = head
        while let i = p?.pointee {
            defer { p = i.ifa_next }
            guard let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), let m = i.ifa_netmask,
                  i.ifa_flags & UInt32(IFF_UP) != 0, i.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            func v(_ s: UnsafeMutablePointer<sockaddr>) -> UInt32 { s.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) } }
            let raw = v(a); out.append(.init(name: String(cString: i.ifa_name), ip: text(raw), mask: v(m), raw: raw))
        }
        return out.filter { !$0.ip.hasPrefix("169.254.") }
    }
    static func text(_ v: UInt32) -> String { "\(v >> 24).\(v >> 16 & 255).\(v >> 8 & 255).\(v & 255)" }
    static func isPrivate(_ ip: String) -> Bool {
        let p = ip.split(separator: ".").compactMap { Int($0) }; guard p.count == 4 else { return false }
        return p[0] == 10 || (p[0] == 172 && (16...31).contains(p[1])) || (p[0] == 192 && p[1] == 168)
    }
    static func isTailnet(_ ip: String) -> Bool {
        let p = ip.split(separator: ".").compactMap { Int($0) }; return p.count == 4 && p[0] == 100 && (64...127).contains(p[1])
    }
    static func route() -> (gateway: String?, iface: String?) {
        let o = Shell.run("/sbin/route", ["-n", "get", "default"], timeout: 3).out
        func f(_ k: String) -> String? { o.split(separator: "\n").first { $0.contains(k) }?.split(separator: ":").last.map { $0.trimmingCharacters(in: .whitespaces) } }
        return (f("gateway:"), f("interface:"))
    }
    /// 여러 주소를 한꺼번에 두드려 열린 곳만 돌려준다. 254개도 ms 안에 끝난다
    static func sweep(_ hosts: [String], _ port: UInt16 = 5555, ms: Int = 700) -> [String] {
        var fds: [pollfd] = [], who: [String] = [], open: [String] = []
        for h in hosts {
            var a = sockaddr_in(); a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET); a.sin_port = port.bigEndian
            guard inet_pton(AF_INET, h, &a.sin_addr) == 1 else { continue }
            let s = socket(AF_INET, SOCK_STREAM, 0); guard s >= 0 else { break }
            _ = fcntl(s, F_SETFL, O_NONBLOCK)
            let r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
            if r == 0 { open.append(h); close(s) } else if errno == EINPROGRESS { fds.append(pollfd(fd: s, events: Int16(POLLOUT), revents: 0)); who.append(h) } else { close(s) }
        }
        let end = CFAbsoluteTimeGetCurrent() + Double(ms) / 1000; var left = fds.count
        while left > 0 {
            let w = Int32((end - CFAbsoluteTimeGetCurrent()) * 1000); guard w > 0, poll(&fds, nfds_t(fds.count), w) > 0 else { break }
            for i in fds.indices where fds[i].fd >= 0 && fds[i].revents != 0 {
                var e: Int32 = 0, n = socklen_t(4); getsockopt(fds[i].fd, SOL_SOCKET, SO_ERROR, &e, &n)
                if e == 0 { open.append(who[i]) }; close(fds[i].fd); fds[i].fd = -1; left -= 1
            }
        }
        for f in fds where f.fd >= 0 { close(f.fd) }
        return open
    }
    static func open(_ host: String, _ port: Int = 5555, wait: Int = 1) -> Bool {
        Shell.run("/usr/bin/nc", ["-z", "-G", "\(wait)", host, "\(port)"], timeout: Double(wait) + 2).ok
    }
}

/// 폰에 보이는 이 맥의 이름
/// 다른 기기에 보이는 이 맥의 이름. 설정에서 바꿀 수 있다
var MAC_NAME: String { ProcessInfo.processInfo.environment["BAEKCO_NAME"] ?? UserDefaults.standard.string(forKey: "macName").flatMap { $0.isEmpty ? nil : $0 } ?? Host.current().localizedName ?? "Mac" }
