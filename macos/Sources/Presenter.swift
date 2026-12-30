// 발표 대본: PowerPoint/Keynote 의 현재 슬라이드 노트를 읽어 폰·태블릿 브라우저에 보여준다. 기기에 앱을 깔 필요가 없다.
import SwiftUI

enum ScriptSource: String, CaseIterable, Identifiable {
    case powerpoint, keynote, text
    var id: String { rawValue }
    var label: String { switch self { case .powerpoint: "PowerPoint"; case .keynote: "Keynote"; case .text: "직접 붙여넣기" } }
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

    func set(_ on: Bool) {
        guard on != isOn else { return }
        if on {
            server.onCommand = { [weak self] c in self?.command(c) }
            server.onViewers = { [weak self] n in self?.viewers = n }
            server.start { ok in
                guard ok else { self.slide.status = "off"; return }
                self.isOn = true; self.refreshURLs(); self.startWatcher()
            }
        } else {
            isOn = false; watcher?.terminate(); watcher = nil; began = nil
            var s = Slide(); s.status = "off"; slide = s; server.push(s)
            server.stop(); viewers = 0
        }
    }
    func refreshURLs() {
        DispatchQueue.global().async {
            let r = Net.route()
            let a = Net.addresses().filter { $0.name.hasPrefix("en") || $0.name.hasPrefix("bridge") || Net.isTailnet($0.ip) }
                .sorted { ($0.name == r.iface ? 0 : 1) < ($1.name == r.iface ? 0 : 1) }
            DispatchQueue.main.async { self.urls = a.map { "http://\($0.ip):\(self.server.port)/?k=\(self.server.token)" } }
        }
    }
    /// 연결된 갤럭시에 주소·QR 없이 바로 띄우기 (adb 로 통로를 열어 Wi-Fi 가 달라도 된다)
    func open(on d: Device, screen: Bool = false) {
        guard let t = d.transport else { return }
        let port = server.port, url = "http://localhost:\(port)/?k=\(server.token)\(screen ? "&v=screen" : "")"
        DispatchQueue.global().async {
            Shell.run("adb", ["-s", t, "reverse", "tcp:\(port)", "tcp:\(port)"])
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
    func resend() { if isOn { update(slide) } }

    private func showText() {
        let parts = text.components(separatedBy: "\n---").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-\n ")) }.filter { !$0.isEmpty }
        var s = Slide()
        if parts.isEmpty { s.status = "none" } else {
            page = min(max(page, 0), parts.count - 1)
            s.status = "ok"; s.live = true; s.title = "직접 쓴 대본"; s.index = page + 1; s.count = parts.count; s.notes = parts[page]
            if page + 1 < parts.count { s.nextNotes = parts[page + 1] }
        }
        if isOn { update(s) } else { slide = s }
    }

    func command(_ c: String) {
        if c == "reset" { if began != nil { began = Date() }; resend(); return }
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
