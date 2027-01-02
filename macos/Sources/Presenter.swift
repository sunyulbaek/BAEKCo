// 발표 대본: PowerPoint/Keynote 의 현재 슬라이드 노트를 읽어 폰·태블릿 브라우저에 보여준다. 기기에 앱을 깔 필요가 없다.
import SwiftUI

enum ScriptSource: String, CaseIterable, Identifiable {
    case powerpoint, keynote, text
    var id: String { rawValue }
    var label: String { switch self { case .powerpoint: "PowerPoint"; case .keynote: "Keynote"; case .text: L("직접 입력", "Type it in") } }
    var bundle: String { self == .powerpoint ? "com.microsoft.Powerpoint" : "com.apple.Keynote" }
    var installed: Bool { self == .text || NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) != nil }
}

struct Slide: Codable, Equatable {
    var status = "closed"        // ok, none, closed, denied, off
    var live = false, title = "", index = 0, count = 0, heading = "", notes = "", nextHeading = "", nextNotes = ""
    var elapsed: Double = 0, display = false
}

final class Presenter: ObservableObject {
    static let shared = Presenter()
    @Published private(set) var slide = Slide()
    @Published private(set) var isOn = false
    @Published var viewers = 0
    @Published var source = ScriptSource(rawValue: UserDefaults.standard.string(forKey: "source") ?? "") ?? .powerpoint {
        didSet { UserDefaults.standard.set(source.rawValue, forKey: "source"); if isOn { startWatcher() } }
    }
    @Published var text = UserDefaults.standard.string(forKey: "scriptText") ?? "" {
        didSet { UserDefaults.standard.set(text, forKey: "scriptText"); if source == .text { showText() } }
    }
    @Published private(set) var urls: [String] = []
    let server = Server()
    private var watcher: Process?, buffer = Data(), began: Date?, page = 0

    var quitting = false       // 끄지 않고 종료했다면 다음에 열 때 다시 켠다
    private var asking = false                                  // 손님 폰의 허용 화면을 위해 열어 둠
    private(set) var serving = false                       // 서버가 열려 있음 (대본이나 조이스틱 중 하나라도 켜짐)
    @Published private(set) var padsOn = false
    private var autoPads = false
    private var waiting: [(Bool) -> Void] = []
    private func serve(_ done: @escaping (Bool) -> Void) {
        if serving { done(true); return }
        waiting.append(done); guard waiting.count == 1 else { return }      // 켜지는 중에 또 부르면 같은 서버를 함께 기다린다
        server.onCommand = { [weak self] c in self?.command(c) }
        server.app.onCommand = { [weak self] c in self?.command(c) }
        server.app.onInput = { id, d in DispatchQueue.main.async { if let r = Trackpad.shared.bounds(id) { if !Trackpad.dry { PenInput.shared.handle(d, bounds: r) } else { dlog("direct \(d.count / 24)") } } else { PenInput.shared.handle(d, bounds: SideDisplay.shared.bounds) } } }
        server.app.onTrack = { id, n, see in DispatchQueue.main.async { Trackpad.shared.want(id, n, see) } }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.sendInfo() }
        server.app.onServers = { id, o in DispatchQueue.main.async { if let o { Servers.shared.phone(id, o) } else { Servers.shared.gone(id) } } }
        server.app.onType = { id, o in DispatchQueue.main.async { Trackpad.shared.type(id, o) } }
        server.app.onMove = { id, d in DispatchQueue.main.async { Trackpad.shared.handle(id, d) } }
        server.app.onPad = { [weak self] in DispatchQueue.main.async { if self?.padsOn == false { self?.setPads(true) } } }
        server.onViewers = { [weak self] n in self?.viewers = n }
        server.start { ok in self.serving = ok; if ok { self.refreshURLs() }; let w = self.waiting; self.waiting = []; w.forEach { $0(ok) } }
    }
    /// 폰이 언제든 맥을 찾을 수 있게, 앱이 켜져 있는 동안은 늘 대기한다(열쇠가 있는 폰만 들어온다)
    func standby() { serve { ok in if ok && !self.isOn && self.slide.status != "off" { var s = Slide(); s.status = "off"; self.slide = s; self.server.push(s) } } }
    private var closing = false
    private func rest() { if closing && serving { serving = false; server.stop(); viewers = 0 } }
    func set(_ on: Bool) {
        guard on != isOn else { return }
        if on {
            serve { ok in
                guard ok else { self.slide.status = "off"; return }
                self.isOn = true; UserDefaults.standard.set(true, forKey: "serverOn"); self.startWatcher(); self.sendInfo()
            }
        } else {
            isOn = false; UserDefaults.standard.set(quitting, forKey: "serverOn"); watcher?.terminate(); watcher = nil; began = nil
            var s = Slide(); s.status = "off"; slide = s; server.push(s); sendInfo(); rest()
        }
    }
    /// 손님 폰에 허용 화면 띄우기. 앱이 없어도 되도록 폰의 브라우저로 연다
    func openAsk(on d: Device, _ n: String, done: @escaping (Bool) -> Void) {
        guard let t = d.transport else { return done(false) }
        let first = !serving
        serve { ok in
            guard ok else { return done(false) }
            self.asking = true; if first && !self.isOn { var s = Slide(); s.status = "off"; self.slide = s; self.server.push(s) }
            let port = self.server.port
            DispatchQueue.global().async {
                Shell.run("adb", ["-s", t, "reverse", "tcp:\(port)", "tcp:\(port)"])
                let r = Shell.run("adb", ["-s", t, "shell", "input keyevent KEYCODE_WAKEUP; am start -a android.intent.action.VIEW -d 'http://localhost:\(port)/ask?ask=\(n)'"])
                DispatchQueue.main.async { done(r.ok && !r.out.contains("Error")) }
            }
        }
    }
    func endAsk() { if asking && !DeviceManager.shared.devices.contains(where: { $0.guest != nil && $0.online }) { asking = false; rest() } }
    /// 폰을 조이스틱으로 쓰기
    func setPads(_ on: Bool, auto: Bool = false) {
        autoPads = on && auto
        guard on != padsOn else { return }
        if on {
            serve { ok in
                guard ok else { return }
                self.padsOn = true; self.server.padsOn = true
                if !self.isOn { var s = Slide(); s.status = "off"; self.slide = s; self.server.push(s) }
                self.sendInfo()
            }
        } else { padsOn = false; server.padsOn = false; sendInfo(); rest() }
        if !auto { UserDefaults.standard.set(on, forKey: "padsOn") }
    }
    /// BAEKGAME 이 켜지면 조이스틱도 켜고, 꺼지면 저절로 켠 것만 끈다
    func startPads() {
        PadHub.shared.onGame = { on in
            if on { if UserDefaults.standard.object(forKey: "autoPads") as? Bool ?? true, !self.padsOn { self.setPads(true, auto: true) } }
            else if self.autoPads { DispatchQueue.main.asyncAfter(deadline: .now() + 20) { if self.autoPads && !PadHub.shared.linked { self.setPads(false, auto: true) } } }
        }
        PadHub.shared.start(server.queue); standby()
        if UserDefaults.standard.bool(forKey: "padsOn") { setPads(true) }
    }
    func quit() { closing = true; quitting = isOn; let p = padsOn; set(false); if p { padsOn = false; server.padsOn = false }; asking = false; rest() }
    func refreshURLs() {
        DispatchQueue.global().async {
            let r = Net.route()
            let a = Net.addresses().filter { $0.name.hasPrefix("en") || $0.name.hasPrefix("bridge") || Net.isTailnet($0.ip) }
                .sorted { ($0.name == r.iface ? 0 : 1) < ($1.name == r.iface ? 0 : 1) }
            DispatchQueue.main.async {
                self.urls = a.map { "http://\($0.ip):\(self.server.port)/?k=\(self.server.token)" }
                // 케이블·adb 통로 → Tailscale(암호화) → 같은 Wi-Fi 순서로 시도하게 한다
                self.hosts = (["127.0.0.1"] + a.map(\.ip).sorted { Net.isTailnet($0) && !Net.isTailnet($1) }).map { "\($0):\(self.server.port)" }
                self.sendInfo()
            }
        }
    }
    /// 대본 화면이 꺼져 있으면 켜고 나서 띄운다
    func show(on d: Device) {
        if isOn { open(on: d) } else { set(true); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.open(on: d) } }
    }
    func showPad(on d: Device) { let w = serving ? 0 : 0.6; setPads(true); DispatchQueue.main.asyncAfter(deadline: .now() + w) { self.open(on: d, mode: "pad") } }
    /// 연결된 갤럭시에 주소·QR 없이 바로 띄우기 (adb 로 통로를 열어 Wi-Fi 가 달라도 된다)
    func open(on d: Device, screen: Bool = false, mode m: String? = nil) {
        guard let t = d.transport else { return }
        let port = server.port, mode = m ?? (screen ? "screen" : "script")
        let url = mode == "pad" ? "http://localhost:\(port)/pad?g=\(server.guest)" : "http://localhost:\(port)/?k=\(server.token)\(screen ? "&v=screen" : "")"
        let app = d.app > 0 && d.guest == nil          // 손님에게는 맥 열쇠를 주지 않는다
        guard d.guest == nil || mode == "pad" else { return }
        let list = hosts.isEmpty ? "127.0.0.1:\(port)" : hosts.joined(separator: ","), key = server.token
        DispatchQueue.global().async {
            Shell.run("adb", ["-s", t, "reverse", "tcp:\(port)", "tcp:\(port)"])
            if app {
                let r = Shell.run("adb", ["-s", t, "shell", "am start -n \(PhoneApp.id)/.MainActivity --es k '\(key)' --es hosts '\(list)' --es mode \(mode)"])
                dlog("open app on \(d.id) ok=\(r.ok)"); return
            }
            let r = Shell.run("adb", ["-s", t, "shell", "am start -a android.intent.action.VIEW -d '\(url)'"])
            dlog("open script on \(d.id) ok=\(r.ok)")
        }
    }

    private func startWatcher() {
        watcher?.terminate(); watcher = nil; buffer = Data(); began = nil
        if source == .text { page = 0; showText(); return }
        guard source.installed, let path = Bundle.main.path(forResource: source.rawValue, ofType: "applescript"),
              let p = Shell.make("/usr/bin/osascript", [path]) else { update(Slide()); return }
        let pipe = Pipe(); p.standardError = pipe; p.standardOutput = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { if self.watcher === p { self.receive(d) } }
        }
        p.terminationHandler = { p in DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if self.watcher === p && self.isOn { self.startWatcher() } } }
        do { try p.run(); watcher = p } catch { dlog("watcher \(error)") }
    }
    private func receive(_ d: Data) {
        buffer.append(d)
        while let i = buffer.firstIndex(of: 30) {
            let rec = String(decoding: buffer[buffer.startIndex..<i], as: UTF8.self).trimmingCharacters(in: .newlines)
            buffer = Data(buffer[(i + 1)...])
            let f = rec.components(separatedBy: "\u{1F}")
            var s = Slide(); s.status = f[0]
            if f.count >= 9 {
                func clean(_ t: String) -> String {
                    t.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
                        .replacingOccurrences(of: "\u{0B}", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                }
                s.live = f[1] == "true"; s.title = f[2]; s.index = Int(f[3]) ?? 0; s.count = Int(f[4]) ?? 0
                s.heading = clean(f[5]); s.notes = clean(f[6]); s.nextHeading = clean(f[7]); s.nextNotes = clean(f[8])
            }
            update(s)
        }
    }
    private func update(_ new: Slide) {
        var s = new
        if s.live { if began == nil { began = Date() } } else { began = nil }
        s.elapsed = began.map { -$0.timeIntervalSinceNow } ?? 0
        s.display = SideDisplay.shared.isOn
        slide = s; server.push(s)
    }
    func resend() { if isOn { update(slide) }; sendInfo() }
    private(set) var hosts: [String] = []
    /// 폰 앱에 맥의 이름·주소·보조 모니터 상태를 알린다
    func sendInfo() {
        guard serving else { return }
        let d: [String: Any] = ["script": isOn, "pads": padsOn, "mac": MAC_NAME, "hosts": hosts, "display": SideDisplay.shared.isOn,
                                "lang": Lang.shared.pick, "needsPermission": SideDisplay.shared.needsPermission, "input": PenInput.shared.ready || Trackpad.dry, "capture": CGPreflightScreenCaptureAccess(), "screens": Trackpad.screens(), "net": NetWatch.shared.info]
        if let j = try? JSONSerialization.data(withJSONObject: d, options: .sortedKeys) { server.push(info: j) }
    }

    private func showText() {
        let parts = text.components(separatedBy: "\n---").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-\n ")) }.filter { !$0.isEmpty }
        var s = Slide()
        if parts.isEmpty { s.status = "none" } else {
            page = min(max(page, 0), parts.count - 1)
            s.status = "ok"; s.live = true; s.title = L("직접 쓴 대본", "My script"); s.index = page + 1; s.count = parts.count; s.notes = parts[page]
            if page + 1 < parts.count { s.nextNotes = parts[page + 1] }
        }
        if isOn { update(s) } else { slide = s }
    }

    func command(_ c: String) {
        if c == "reset" { if began != nil { began = Date() }; resend(); return }
        switch c {
        case "undo": PenInput.shared.undo(); return
        case "redo": PenInput.shared.undo(redo: true); return
        case "display:on": SideDisplay.shared.set(true); sendInfo(); return
        case "script:on": set(true); return
        case "pads:on": setPads(true); return
        case "display:off": SideDisplay.shared.set(false); return
        default: break
        }
        guard c == "next" || c == "prev" else { return }
        let fwd = c == "next", src: String
        switch source {
        case .text: page += fwd ? 1 : -1; showText(); return
        case .powerpoint: src = "tell application id \"com.microsoft.Powerpoint\" to if (count of slide show windows) > 0 then go to \(fwd ? "next" : "previous") slide (slideshow view of slide show window 1)"
        case .keynote: src = "tell application id \"com.apple.Keynote\" to if playing then show \(fwd ? "next" : "previous")"
        }
        DispatchQueue.global(qos: .userInteractive).async { let r = Shell.run("/usr/bin/osascript", ["-e", src], timeout: 4); if !r.ok { dlog("cmd \(c): \(r.out)") } }
    }
}
