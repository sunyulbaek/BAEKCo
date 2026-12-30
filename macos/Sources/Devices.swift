// 갤럭시(안드로이드) 기기 찾기·기억하기·자동 재연결
//  케이블: 꽂으면 바로. Wi-Fi 불필요.
//  핫스팟: 맥이 폰 핫스팟에 붙으면 폰 = 게이트웨이이므로 그 주소로 바로 연결.
//  같은 Wi-Fi: 기억한 주소 → 안 되면 같은 망에서 찾기.
import SwiftUI
import Network

struct SavedDevice: Codable { var serial: String, name: String, model: String, hosts: [String], auto: Bool, color: Int }

enum Link: String { case usb = "케이블", wifi = "Wi-Fi", hotspot = "핫스팟", remote = "원격" }

struct Device: Identifiable, Equatable {
    let id: String
    var name: String, model: String, color: Int, auto: Bool
    var usb: String?, wifi: String?, link: Link?
    var battery: Int?
    var online: Bool { usb != nil || wifi != nil }
    var transport: String? { usb ?? wifi }
}

final class DeviceManager: ObservableObject {
    static let shared = DeviceManager()
    @Published private(set) var devices: [Device] = []
    @Published private(set) var searching = false
    @Published private(set) var needsAllow = false          // 폰에 'USB 디버깅 허용' 창이 떠 있음
    @Published private(set) var blocked = false             // 로컬 네트워크 권한 꺼짐
    @Published private(set) var mirroring: Set<String> = []
    @Published private(set) var starting: Set<String> = []
    @Published private(set) var network = ""
    @Published var message: String?
    let toolsMissing = Shell.find("adb") == nil || Shell.find("scrcpy") == nil

    private let q = DispatchQueue(label: "adb"), connectQ = DispatchQueue(label: "connect")
    private var server: Process?
    private struct Info { var serial: String, name: String, model: String, battery: Int?, hosts: [String], tcp: Bool }
    private var infos: [String: Info] = [:]                  // 전송 경로별 정보 (q 전용)
    private var infoAge: [String: Date] = [:]
    private var tcpDone: Set<String> = []
    private var accept: Set<String> = []                     // 사용자가 직접 찾기로 붙인 주소
    private var gateway: String?
    private var saved: [String: SavedDevice] = [:]           // 메인 스레드 전용
    private let file = SUPPORT.appendingPathComponent("devices.json")
    private var mirrors: [String: Process] = [:], wanted: Set<String> = [], fails: [String: Int] = [:], retryAt: [String: Date] = [:]
    private let monitor = NWPathMonitor()
    private var timer: Timer?
    private var scanned: Set<String> = []
    private var connecting = false

    // MARK: 시작과 끝
    func start() {
        if let d = try? Data(contentsOf: file), let s = try? JSONDecoder().decode([SavedDevice].self, from: d) {
            for x in s { saved[x.serial] = x }
        }
        wanted = Set(saved.values.filter(\.auto).map(\.serial))
        guard !toolsMissing else { return }
        askLocalNetwork()
        q.async { self.startServer() }
        // 이전 버전(BAEKCO Galaxy Mirroring)이 기억하던 폰 이어받기
        if saved.isEmpty, let ip = try? String(contentsOf: HOME.appendingPathComponent(".baekco-mirroring-ip"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !ip.isEmpty {
            connectTo(ip) { _ in }
        }
        monitor.pathUpdateHandler = { [weak self] _ in DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.networkChanged() } }
        monitor.start(queue: .global())
        timer = .scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        rebuild([:], usb: [:], wifi: [:])
    }
    func stop() {
        timer?.invalidate(); monitor.cancel()
        mirrors.values.forEach { $0.terminate() }
        server?.terminate()
    }

    /// 앱이 직접 접속을 시도해야 macOS 가 '로컬 네트워크' 허용 창을 띄운다. adb 는 그 권한을 물려받는다.
    private func askLocalNetwork() {
        let host = saved.values.first?.hosts.first ?? "192.168.0.1"
        let c = NWConnection(host: .init(host), port: 5555, using: .tcp); c.start(queue: .global())
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { c.cancel() }
    }
    private func startServer() {
        // 이전 실행이 남긴 서버는 이 앱의 네트워크 권한이 없어 'No route to host' 가 난다 → 새로 띄운다
        Shell.run("adb", ["kill-server"], timeout: 4)
        guard let p = Shell.make("adb", ["nodaemon", "server"]) else { return }
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run(); server = p } catch { dlog("adb server failed \(error)") }
        for _ in 0..<20 { if Net.open("127.0.0.1", 5037) { break }; usleep(150_000) }
        dlog("adb server ready")
    }

    // MARK: 2초마다 상태 읽기
    private var busy = false
    private func tick() {
        guard !busy else { return }
        busy = true
        q.async { self.poll(); DispatchQueue.main.async { self.busy = false; self.relaunch(); self.reconnect() } }
    }
    private func poll() {
        if server?.isRunning != true { startServer() }
        var usb: [String: String] = [:], wifi: [String: String] = [:], allow = false, seen: Set<String> = []
        for l in Shell.run("adb", ["devices"], timeout: 5).out.split(separator: "\n").dropFirst() {
            let f = l.split(whereSeparator: { $0 == "\t" || $0 == " " }).map(String.init); guard f.count >= 2 else { continue }
            let t = f[0], tcp = t.contains(":") || t.contains("_adb-tls")
            switch f[1] {
            case "device":
                seen.insert(t)
                guard let i = identify(t) else { continue }
                if tcp && !knownNow(i.serial) && !accept.contains(t) && usb[i.serial] == nil {
                    Shell.run("adb", ["disconnect", t]); dlog("ignored unknown \(t)"); continue   // 다른 사람 기기
                }
                if tcp { if wifi[i.serial] == nil || t.hasSuffix(":5555") { wifi[i.serial] = t } } else { usb[i.serial] = t }
            case "unauthorized", "authorizing":
                if !tcp || accept.contains(t) { allow = true } else { Shell.run("adb", ["disconnect", t]) }
            case "offline" where tcp: Shell.run("adb", ["disconnect", t])
            default: break
            }
        }
        for k in infos.keys where !seen.contains(k) { infos[k] = nil; infoAge[k] = nil }
        var by: [String: Info] = [:]
        for i in infos.values { if let o = by[i.serial] { by[i.serial]?.hosts = Array(Set(o.hosts + i.hosts)) } else { by[i.serial] = i } }
        for (s, t) in usb { enableWireless(s, t) }
        DispatchQueue.main.async { self.needsAllow = allow; self.rebuild(by, usb: usb, wifi: wifi) }
    }
    private var knownSerials: Set<String> = []; private let lock = NSLock()
    private func knownNow(_ s: String) -> Bool { lock.lock(); defer { lock.unlock() }; return knownSerials.contains(s) }

    private func identify(_ t: String) -> Info? {
        if let i = infos[t], let a = infoAge[t], -a.timeIntervalSinceNow < 30 { return i }
        let o = Shell.run("adb", ["-s", t, "shell", "getprop ro.serialno; getprop ro.product.model; settings get global device_name; dumpsys battery | grep -m1 '  level'; getprop service.adb.tcp.port; ip -f inet addr | grep 'inet '"], timeout: 6)
        let l = o.out.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        guard o.ok || l.count > 4, l.count > 4, !l[0].isEmpty, !l[0].contains("error") else { return infos[t] }
        let hosts = l.dropFirst(5).filter { $0.contains("wlan") || $0.contains("ap") || $0.contains("rndis") || $0.contains("tun") }
            .compactMap { $0.trimmingCharacters(in: .whitespaces).split(separator: " ").dropFirst().first?.split(separator: "/").first.map(String.init) }
        let i = Info(serial: l[0], name: l[2].isEmpty || l[2] == "null" ? l[1] : l[2], model: l[1],
                     battery: Int(l[3].filter(\.isNumber)), hosts: hosts, tcp: l[4] == "5555")
        infos[t] = i; infoAge[t] = Date()
        return i
    }

    /// 케이블을 뽑아도 이어지도록 무선 포트를 한 번 열어 둔다
    private func enableWireless(_ serial: String, _ t: String) {
        guard UserDefaults.standard.object(forKey: "keepWireless") as? Bool ?? true,
              !tcpDone.contains(serial), let i = infos[t] else { return }
        tcpDone.insert(serial)
        if !i.tcp { Shell.run("adb", ["-s", t, "tcpip", "5555"]); infos[t] = nil; dlog("wireless port opened \(serial)"); sleep(2) }
    }

    private func rebuild(_ by: [String: Info], usb: [String: String], wifi: [String: String]) {
        var changed = false
        for (s, i) in by where usb[s] != nil || wifi[s] != nil {
            var d = saved[s] ?? SavedDevice(serial: s, name: i.name, model: i.model, hosts: [], auto: false, color: saved.count % CardStyle.all.count)
            let hosts = Array((i.hosts + d.hosts.filter { !i.hosts.contains($0) }).prefix(6))
            if saved[s] == nil || Set(d.hosts) != Set(hosts) || d.name != i.name { d.hosts = hosts; d.name = i.name; saved[s] = d; changed = true }
        }
        if changed { store() }
        lock.lock(); knownSerials = Set(saved.keys); lock.unlock()
        let gw = gateway
        let list = saved.values.map { s -> Device in
            let u = usb[s.serial], w = wifi[s.serial], ip = w?.split(separator: ":").first.map(String.init) ?? ""
            let link: Link? = u != nil ? .usb : w == nil ? nil : ip == gw ? .hotspot : Net.isTailnet(ip) ? .remote : .wifi
            return Device(id: s.serial, name: s.name, model: s.model, color: s.color, auto: s.auto, usb: u, wifi: w, link: link, battery: by[s.serial]?.battery)
        }.sorted { ($0.online ? 0 : 1, $0.name, $0.id) < ($1.online ? 0 : 1, $1.name, $1.id) }
        if list != devices { devices = list }
    }
    private func store() { try? JSONEncoder().encode(Array(saved.values)).write(to: file, options: .atomic) }

    // MARK: 자동 재연결
    private var lastTry = Date.distantPast
    private func reconnect() {
        let lost = devices.filter { !$0.online }
        guard !lost.isEmpty, !connecting, !searching, -lastTry.timeIntervalSinceNow > 5 else { return }
        lastTry = Date(); connecting = true
        var hosts: [String] = []
        for d in lost { hosts += saved[d.id]?.hosts ?? [] }
        if let g = gateway { hosts.insert(g, at: 0) }        // 폰 핫스팟
        connectQ.async {
            self.connect(Array(NSOrderedSet(array: hosts)) as! [String])
            DispatchQueue.main.async { self.connecting = false }
        }
    }
    @discardableResult
    private func connect(_ hosts: [String]) -> Int {
        let g = DispatchGroup(), l = NSLock(); var open: [String] = []
        for h in hosts { g.enter(); DispatchQueue.global().async { if Net.open(h) { l.lock(); open.append(h); l.unlock() }; g.leave() } }
        g.wait()
        var n = 0, block = false
        for h in open {
            let o = Shell.run("adb", ["connect", "\(h):5555"], timeout: 6).out
            if o.contains("No route to host") { block = true }
            if o.contains("connected to") { n += 1 }
            dlog("connect \(h): \(o.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        if !open.isEmpty { DispatchQueue.main.async { self.blocked = block && n == 0 } }
        return n
    }
    private func networkChanged() {
        connectQ.async {
            let r = Net.route(), a = Net.addresses().first { $0.name == r.iface }
            DispatchQueue.main.async {
                self.gateway = r.gateway; self.network = a?.ip ?? ""; self.lastTry = .distantPast
                // 새 사설망(집·사무실)에 처음 붙었을 때만 한 번 자동으로 찾는다. 학교 같은 공용망은 버튼으로.
                guard let a, Net.isPrivate(a.ip), self.devices.contains(where: { !$0.online }) else { return }
                let key = Net.text(a.raw & a.mask) + (r.gateway ?? "")
                if self.scanned.insert(key).inserted { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.search(manual: false) } }
            }
        }
    }
    /// 같은 Wi-Fi 에서 찾기
    func search(manual: Bool = true) {
        guard !searching, manual || devices.contains(where: { !$0.online }) else { return }
        searching = true; message = nil
        connectQ.async {
            let r = Net.route()
            var found: [String] = []
            if let a = Net.addresses().first(where: { $0.name == r.iface }) {
                let base = a.raw & 0xFFFFFF00
                let g = DispatchGroup(), l = NSLock(), slots = DispatchSemaphore(value: 48)
                let pool = DispatchQueue(label: "scan", attributes: .concurrent)
                for i in 1..<255 where base + UInt32(i) != a.raw {
                    slots.wait(); g.enter()
                    pool.async { let h = Net.text(base + UInt32(i)); if Net.open(h) { l.lock(); found.append(h); l.unlock() }; slots.signal(); g.leave() }
                }
                g.wait()
            }
            // 무선 디버깅으로 페어링한 기기
            for line in Shell.run("adb", ["mdns", "services"], timeout: 4).out.split(separator: "\n") where line.contains("_adb-tls-connect") {
                if let ep = line.split(whereSeparator: { $0 == "\t" || $0 == " " }).last.map(String.init) { if manual { self.q.sync { _ = self.accept.insert(ep) } }; Shell.run("adb", ["connect", ep]) }
            }
            if manual { self.q.sync { for h in found { self.accept.insert("\(h):5555") } } }
            self.connect(found)
            sleep(2)
            DispatchQueue.main.async {
                self.searching = false; self.tick()
                if manual && !self.devices.contains(where: \.online) && found.isEmpty {
                    self.message = "이 Wi-Fi에서는 찾지 못했어요. 케이블을 꽂거나 폰 핫스팟으로 연결해 보세요."
                }
            }
        }
    }
    func pair(_ hostPort: String, code: String, done: @escaping (Bool) -> Void) {
        connectQ.async {
            let ok = Shell.run("adb", ["pair", hostPort, code], timeout: 15).out.lowercased().contains("success")
            DispatchQueue.main.async { done(ok); if ok { self.search() } }
        }
    }
    func connectTo(_ ip: String, done: @escaping (Bool) -> Void) {
        connectQ.async {
            self.q.sync { _ = self.accept.insert("\(ip):5555") }
            let ok = self.connect([ip]) > 0
            DispatchQueue.main.async { done(ok) }
        }
    }
    func forget(_ d: Device) {
        setMirror(d, false); saved[d.id] = nil; store()
        lock.lock(); knownSerials.remove(d.id); lock.unlock()
        if let w = d.wifi { q.async { self.accept.remove(w); Shell.run("adb", ["disconnect", w]) } }
        devices.removeAll { $0.id == d.id }
    }
    func recolor(_ d: Device) {
        saved[d.id]?.color = (d.color + 1) % CardStyle.all.count; store()
        if let i = devices.firstIndex(where: { $0.id == d.id }) { devices[i].color = (d.color + 1) % CardStyle.all.count }
    }

    // MARK: 화면 보기 (기기마다 창 하나, 여러 대 동시에)
    func setMirror(_ d: Device, _ on: Bool) {
        saved[d.id]?.auto = on; store()
        if on { wanted.insert(d.id); fails[d.id] = 0; retryAt[d.id] = nil; relaunch() }
        else { wanted.remove(d.id); starting.remove(d.id); mirrors[d.id]?.terminate() }
    }
    func restartMirrors() { for p in mirrors.values { p.interrupt() }; for s in wanted { retryAt[s] = Date().addingTimeInterval(1.5) } }

    private func relaunch() {
        for d in devices where d.online && wanted.contains(d.id) && mirrors[d.id] == nil {
            if let r = retryAt[d.id], r > Date() { continue }
            launch(d)
        }
    }
    private func launch(_ d: Device) {
        guard let t = d.transport else { return }
        let ud = UserDefaults.standard
        var a = ["-s", t, "--window-title", "\(APP) · \(d.name)"]
        if ud.object(forKey: "onTop") as? Bool ?? true { a.append("--always-on-top") }
        if ud.bool(forKey: "screenOff") { a.append("--turn-screen-off") }
        if !mirrors.isEmpty { a += ["--window-x", "\(80 + mirrors.count * 420)", "--window-y", "80", "--no-audio"] }   // 두 번째부터 옆에, 소리는 첫 기기만
        guard let p = Shell.make("scrcpy", a) else { return }
        FileManager.default.createFile(atPath: LOGFILE.path, contents: nil, attributes: nil, ifMissing: true)
        if let h = try? FileHandle(forWritingTo: LOGFILE) { h.seekToEndOfFile(); p.standardOutput = h; p.standardError = h }
        let began = Date()
        p.terminationHandler = { p in
            DispatchQueue.main.async {
                guard self.mirrors[d.id] === p else { return }
                self.mirrors[d.id] = nil; self.mirroring.remove(d.id); self.starting.remove(d.id)
                dlog("mirror ended \(d.id) status=\(p.terminationStatus)")
                if p.terminationStatus == 0 && p.terminationReason == .exit && self.retryAt[d.id] ?? .distantPast < Date() {   // 사용자가 창을 닫음
                    self.wanted.remove(d.id); self.saved[d.id]?.auto = false; self.store(); return
                }
                guard self.wanted.contains(d.id) else { return }
                self.fails[d.id] = -began.timeIntervalSinceNow > 20 ? 1 : (self.fails[d.id] ?? 0) + 1
                if self.fails[d.id]! > 4 { self.wanted.remove(d.id); self.message = "\(d.name) 화면을 열지 못했어요. 폰 잠금을 풀고 다시 켜 주세요." }
                self.retryAt[d.id] = Date().addingTimeInterval(2)
            }
        }
        do { try p.run() } catch { return }
        mirrors[d.id] = p; starting.insert(d.id); dlog("mirror \(d.id) via \(t)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if self.mirrors[d.id] === p { self.starting.remove(d.id); self.mirroring.insert(d.id) } }
    }
    func focus(_ d: Device) { if let p = mirrors[d.id] { NSRunningApplication(processIdentifier: p.processIdentifier)?.activate() } }
}

extension FileManager {
    func createFile(atPath p: String, contents: Data?, attributes: [FileAttributeKey: Any]?, ifMissing: Bool) {
        if !fileExists(atPath: p) { createFile(atPath: p, contents: contents, attributes: attributes) }
    }
}
