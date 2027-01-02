// 리눅스 서버. ~/.ssh/config 를 그대로 읽고, 맥의 ssh 로 접속한다. 터미널과 바탕화면(GUI)을 앱 안에서 오간다.
//  터미널은 서버의 tmux 에 머물러서 끊겨도, 폰으로 이어 봐도 하던 작업이 그대로다.
import SwiftUI
import WebKit
import CryptoKit

struct LinuxServer: Codable, Identifiable, Equatable {
    var id: String                       // "cfg:이름" 은 ssh 설정에서 온 것
    var alias = "", host = "", user = "", port = 22
    var nick = "", hidden = false
    var fromConfig: Bool { id.hasPrefix("cfg:") }
    var title: String { nick.isEmpty ? (alias.isEmpty ? host : alias) : nick }
    var target: [String] { fromConfig ? [alias] : ["-p", "\(port)", user.isEmpty ? host : "\(user)@\(host)"] }
    /// 맥과 폰이 같은 서버를 알아보는 열쇠
    var key: String { "\(user)@\(host):\(port)" }
    var line: String { "\(user)@\(host)" + (port == 22 ? "" : ":\(port)") }
}
struct Probe: Decodable, Equatable {
    struct Gpu: Decodable, Equatable { let i: Int?, name: String, use: Int?, mem: Int?, total: Int?, temp: Int?, who: [String]?; var free: Bool { (use ?? 0) < 10 && (mem ?? 0) < max(1500, (total ?? 0) / 20) } }
    let host: String, gui: Bool, tmux: Bool, gpus: [Gpu], load: Double, cpus: Int, note: String?, ram: Int?, ramUsed: Int?
}

final class Servers: ObservableObject {
    static let shared = Servers()
    enum Health: Equatable { case unknown, checking, ok(Probe), down(String) }
    struct Phone: Codable, Identifiable, Equatable { var id: String { key }; var name: String, key: String, servers: [String] }
    @Published private(set) var all: [LinuxServer] = []
    @Published private(set) var health: [String: Health] = [:]
    @Published private(set) var phones: [Phone] = []
    @Published var open: String?                         // 지금 보고 있는 서버
    @Published private(set) var live: [String: LiveServer] = [:]
    var shown: [LinuxServer] { all.filter { !$0.hidden } }
    private static func load<T: Decodable>(_ k: String) -> T? { UserDefaults.standard.data(forKey: k).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private func keep<T: Encodable>(_ v: T, _ k: String) { if let d = try? JSONEncoder().encode(v) { UserDefaults.standard.set(d, forKey: k) } }
    private init() { all = Self.load("servers") ?? []; phones = Self.load("serverPhones") ?? []; reload() }

    // ---- 목록 ----
    /// ssh 설정의 Host 들을 읽는다(와일드카드 제외). 별명과 숨김은 지킨다
    func reload() {
        let text = (try? String(contentsOf: HOME.appendingPathComponent(".ssh/config"), encoding: .utf8)) ?? ""
        let names = text.split(whereSeparator: \.isNewline).compactMap { l -> [String]? in
            let w = l.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "=" }).map(String.init)
            return w.first?.lowercased() == "host" ? Array(w.dropFirst()) : nil
        }.flatMap { $0 }.filter { !$0.contains(where: { "*?!".contains($0) }) && !$0.hasPrefix("-") }
        DispatchQueue.global().async {
            let found = names.map { n -> LinuxServer in
                var s = LinuxServer(id: "cfg:\(n)", alias: n)
                for l in Shell.run("/usr/bin/ssh", ["-G", n], timeout: 4).out.split(separator: "\n") {
                    let p = l.split(separator: " ", maxSplits: 1).map(String.init); guard p.count == 2 else { continue }
                    if p[0] == "hostname" { s.host = p[1] } else if p[0] == "user" { s.user = p[1] } else if p[0] == "port" { s.port = Int(p[1]) ?? 22 }
                }
                return s
            }
            DispatchQueue.main.async {
                var l = self.all.filter { s in !s.fromConfig || found.contains { $0.id == s.id } }
                for f in found { if let i = l.firstIndex(where: { $0.id == f.id }) { l[i].host = f.host; l[i].user = f.user; l[i].port = f.port } else { l.append(f) } }
                if l != self.all { let more = l.contains { s in !self.all.contains { $0.id == s.id } }; self.all = l; self.keep(l, "servers"); if more { self.check() } }
            }
        }
    }
    func edit(_ id: String, _ f: (inout LinuxServer) -> Void) { guard let i = all.firstIndex(where: { $0.id == id }) else { return }; f(&all[i]); stamp(all[i].key); keep(all, "servers"); live[id]?.name(all[i].title); tellPhones() }

    // ---- 계정 동기화: 나중에 바꾼 쪽을 따른다 ----
    private var stamps = UserDefaults.standard.dictionary(forKey: "serverStamps") as? [String: Int64] ?? [:]
    private var dead = Set(UserDefaults.standard.stringArray(forKey: "serverDead") ?? [])            // 지워서 계정에도 알릴 것
    private func stamp(_ k: String, _ t: Int64 = Cloud.now, mine: Bool = true) { stamps[k] = t; UserDefaults.standard.set(stamps, forKey: "serverStamps"); if mine { Cloud.shared.touch() } }
    /// 계정의 목록을 받아들이고, 올려야 할 줄을 돌려준다
    func merge(_ rows: [Cloud.Row]) -> [Cloud.Row] {
        var l = all, up: [Cloud.Row] = [], fresh = false; let by = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for r in rows {
            if let i = l.firstIndex(where: { $0.key == r.id }) {
                guard r.at > stamps[r.id] ?? 0 else { continue }
                if r.deleted { if l[i].fromConfig { l[i].hidden = true } else { close(l[i].id); l.remove(at: i) } } else { if l[i].title != r.name { l[i].nick = r.name; live[l[i].id]?.name(r.name) }; if l[i].hidden { l[i].hidden = false; fresh = true } }
                stamp(r.id, r.at, mine: false)
            } else if !r.deleted, !dead.contains(r.id), Self.fine(r.host, r.username, r.port) {
                l.append(.init(id: UUID().uuidString, host: r.host, user: r.username, port: r.port, nick: r.name)); stamp(r.id, r.at, mine: false); fresh = true
            }
        }
        if l != all { all = l; keep(l, "servers"); tellPhones() }; if fresh { check() }
        for s in l {
            let r = by[s.key]; if s.hidden && r == nil { continue }
            var gui = r?.gui ?? false; if case .ok(let p)? = health[s.id] { gui = p.gui }
            let keys = UserDefaults.standard.stringArray(forKey: "hostKeys.\(s.host):\(s.port)") ?? r?.host_keys ?? []
            let n = Cloud.Row(id: s.key, name: String(s.title.prefix(80)), host: s.host, username: s.user, port: s.port, host_keys: keys, gui: gui, deleted: s.hidden, at: max(stamps[s.key] ?? 0, r?.at ?? 0, r == nil ? Cloud.now : 0))
            if r != n { up.append(n); stamp(s.key, n.at, mine: false) }
        }
        for k in dead { if let r = by[k], !r.deleted { var x = r; x.deleted = true; x.at = max(Cloud.now, r.at + 1); up.append(x) } else { dead.remove(k) } }
        UserDefaults.standard.set(Array(dead), forKey: "serverDead")
        return up
    }
    private static func fine(_ host: String, _ user: String, _ port: Int) -> Bool {
        let ok = { (s: String, more: String) in !s.isEmpty && !s.hasPrefix("-") && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || more.contains($0)) } }
        return ok(host, ".-_:") && ok(user, ".-_") && (1...65535).contains(port)
    }
    func rename(_ id: String, _ n: String) { edit(id) { $0.nick = String(n.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) } }
    func add(_ nick: String, _ host: String, _ user: String, _ port: Int) -> Bool {
        guard Self.fine(host, user, port) else { return false }
        let s = LinuxServer(id: UUID().uuidString, host: host, user: user, port: port, nick: nick)
        if let i = all.firstIndex(where: { $0.key == s.key }) { edit(all[i].id) { $0.hidden = false; if !nick.isEmpty { $0.nick = nick } } } else { dead.remove(s.key); all.append(s); stamp(s.key); keep(all, "servers") }
        check(); return true
    }
    func remove(_ s: LinuxServer) { close(s.id); if s.fromConfig { edit(s.id) { $0.hidden = true } } else { all.removeAll { $0.id == s.id }; dead.insert(s.key); UserDefaults.standard.set(Array(dead), forKey: "serverDead"); keep(all, "servers"); Cloud.shared.touch() } }
    func unhide() { for s in all where s.hidden { edit(s.id) { $0.hidden = false } } }

    // ---- ssh ----
    /// 한 번 이어진 길을 잠시 남겨 두어 다음 접속은 바로 된다
    static let base: [String] = {
        let d = HOME.appendingPathComponent("Library/Caches/bk"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return ["-o", "ControlMaster=auto", "-o", "ControlPath=\(d.path)/%C", "-o", "ControlPersist=300", "-o", "ConnectTimeout=8", "-o", "ServerAliveInterval=8", "-o", "ServerAliveCountMax=3"]
    }()
    static func quiet(_ s: LinuxServer, _ cmd: String) -> [String] { base + ["-o", "BatchMode=yes", "-T"] + s.target + [cmd] }
    /// desk.py 를 명령줄에 실어 보낸다(서버에 파일을 남기지 않는다)
    static func desk(_ args: String) -> String {
        let d = Bundle.main.url(forResource: "desk", withExtension: "py").flatMap { try? Data(contentsOf: $0) } ?? Data()
        let z = (try? (d as NSData).compressed(using: .zlib) as Data) ?? Data()          // 머리 없는 deflate
        return "exec python3 -c 'import zlib,base64;exec(zlib.decompress(base64.b64decode(\"\(z.base64EncodedString())\"),-15))' \(args)"
    }
    static let shell = "if command -v tmux >/dev/null 2>&1; then exec tmux -u new-session -A -s baekco \\; set mouse on \\; set status off; else exec \"${SHELL:-/bin/sh}\" -l; fi"
    private var checked = 0.0
    @Published private(set) var busy = Set<String>()      // 지금 확인하는 중
    @Published private(set) var seen: Date?                // 마지막으로 읽은 때
    func check(force: Bool = true) {
        let now = CFAbsoluteTimeGetCurrent(); guard !shown.isEmpty, force || now - checked > 20 else { return }; checked = now
        for s in shown {
            if health[s.id] == nil { health[s.id] = .checking }
            guard busy.insert(s.id).inserted else { continue }
            DispatchQueue.global().async {
                let r = Shell.run("/usr/bin/ssh", Self.quiet(s, Self.desk("probe")), timeout: 14), p = r.out.split(separator: "\n").last.flatMap { try? JSONDecoder().decode(Probe.self, from: Data($0.utf8)) }
                DispatchQueue.main.async {
                    self.busy.remove(s.id); self.seen = Date()
                    let h: Health = p.map { .ok($0) } ?? .down(Self.why(r.out)); if self.health[s.id] != h { self.health[s.id] = h; self.tellPhones() }
                    if p != nil { self.learn(s); self.spread() }
                    self.live[s.id]?.gui(p?.gui ?? false)
                }
            }
        }
    }
    static func why(_ s: String) -> String {
        if s.contains("Permission denied") { return L("암호가 필요해요. 터미널을 열어 입력하세요", "Needs a password. Open the terminal to enter it") }
        if s.contains("Host key verification") || s.contains("IDENTIFICATION HAS CHANGED") { return L("서버의 신원이 처음이거나 바뀌었어요. 터미널을 열어 확인하세요", "New or changed host key. Open the terminal to check") }
        if s.contains("resolve") { return L("주소를 찾을 수 없어요", "Address not found") }
        if s.contains("python3") || s.contains("command not found") { return L("접속은 되지만 상태를 읽지 못했어요", "Online, but its status is unavailable") }
        return L("지금 닿지 않아요. 서버나 Tailscale을 확인하세요", "Not reachable. Check the server or Tailscale")
    }

    // ---- 열기 ----
    func show(_ s: LinuxServer, _ view: String? = nil) {
        var gui = false; if case .ok(let p)? = health[s.id] { gui = p.gui } else { check() }
        if let l = live[s.id] { if let view { l.go(view) } } else { live[s.id] = LiveServer(s, gui: gui, view: view ?? UserDefaults.standard.string(forKey: "serverView.\(s.id)") ?? "term") }
        open = s.id
    }
    func close(_ id: String) { live[id]?.close(); live[id] = nil; if open == id { open = nil } }

    // ---- 폰에서도 바로 접속: 폰이 만든 공개 열쇠를 내 계정에 더한다. 비밀 열쇠는 폰을 떠나지 않는다 ----
    static func code(_ key: String) -> String { let h = SHA256.hash(data: Data(key.utf8)).prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }; return String(format: "%06d", h % 1_000_000) }
    static func valid(_ k: String) -> Bool { k.range(of: "^ecdsa-sha2-nistp256 [A-Za-z0-9+/=]{100,200}$", options: .regularExpression) != nil }
    private var asking = false
    private var watching: [ObjectIdentifier: String] = [:]
    func phone(_ who: ObjectIdentifier, _ o: [String: Any]) {
        guard let key = o["key"] as? String, Self.valid(key) else { return }
        watching[who] = key
        if o["t"] as? String == "join" {
            guard !asking else { return }
            let n = String(((o["name"] as? String) ?? "Phone").unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.map(Character.init).prefix(30)), l = shown
            guard !l.isEmpty else { send(who, key); return }
            asking = true; defer { asking = false }
            let a = NSAlert(); a.messageText = L("‘\(n)’에서 서버에 접속하게 할까요?", "Let “\(n)” connect to your servers?")
            a.informativeText = L("폰에 보이는 숫자가 \(Self.code(key)) 인지 확인하세요.\n\n허용하면 이 폰의 열쇠가 아래 서버와 앞으로 더하는 서버의 내 계정에 등록되고, 맥이 꺼져 있어도 폰에서 바로 접속할 수 있어요.\n\n", "Check that the phone shows \(Self.code(key)).\n\nIf allowed, this phone's key is added to your account on the servers below and any you add later, and it can connect even when this Mac is off.\n\n") + l.map { "• \($0.title)  (\($0.line))" }.joined(separator: "\n")
            a.addButton(withTitle: L("허용", "Allow")); a.addButton(withTitle: L("취소", "Cancel")).keyEquivalent = "\u{1b}"; a.buttons[0].keyEquivalent = ""
            NSApp.activate(ignoringOtherApps: true)
            let t = Timer(timeInterval: 120, repeats: false) { _ in NSApp.abortModal() }; RunLoop.main.add(t, forMode: .common)
            let r = a.runModal(); t.invalidate(); a.window.orderOut(nil)
            guard r == .alertFirstButtonReturn else { Presenter.shared.server.tell(who, ["t": "servers", "refused": true, "late": r == .abort]); return }
            approve(key, n) { self.send(who, key) }
        } else { send(who, key) }
    }
    /// 허용한 기기의 열쇠를 모든 서버에 더한다
    func approve(_ key: String, _ name: String, _ done: @escaping () -> Void) {
        let l = shown, n = String(name.prefix(30))
        UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: "refusedKeys") ?? []).filter { $0 != key }, forKey: "refusedKeys")
        DispatchQueue.global().async {
            let ok = l.filter { Self.put(key, n, on: $0) }.map(\.id)
            DispatchQueue.main.async { self.phones.removeAll { $0.key == key }; self.phones.append(.init(name: n, key: key, servers: ok)); self.keep(self.phones, "serverPhones"); dlog("phone key on \(ok.count)/\(l.count) servers"); self.tellPhones(); done() }
        }
    }
    /// 나중에 더한 서버에도, 이미 허용한 기기가 들어갈 수 있게 한다
    private var spreading = false
    private func spread() {
        let todo = phones.flatMap { p in shown.filter { s in if case .ok? = health[s.id] { return !p.servers.contains(s.id) }; return false }.map { (p, $0) } }
        guard !spreading, !todo.isEmpty else { return }; spreading = true
        DispatchQueue.global().async {
            let ok = todo.filter { Self.put($0.0.key, $0.0.name, on: $0.1) }
            DispatchQueue.main.async { self.spreading = false; for (p, s) in ok { if let i = self.phones.firstIndex(where: { $0.key == p.key }), !self.phones[i].servers.contains(s.id) { self.phones[i].servers.append(s.id) } }; if !ok.isEmpty { self.keep(self.phones, "serverPhones"); self.tellPhones() } }
        }
    }
    /// 서버의 신원(호스트 열쇠)을 이미 믿는 접속 안에서 읽어 둔다
    private func learn(_ s: LinuxServer) {
        let k = "hostKeys.\(s.host):\(s.port)"; guard UserDefaults.standard.stringArray(forKey: k) == nil else { return }
        DispatchQueue.global().async { let v = Self.identity(s); if !v.isEmpty { DispatchQueue.main.async { UserDefaults.standard.set(v, forKey: k); Cloud.shared.touch(); self.tellPhones() } } }
    }
    private static func identity(_ s: LinuxServer) -> [String] {
        Shell.run("/usr/bin/ssh", quiet(s, "cat /etc/ssh/ssh_host_*_key.pub"), timeout: 12).out.split(separator: "\n").compactMap { l in let w = l.split(separator: " "); return w.count >= 2 && (w[0].hasPrefix("ssh-") || w[0].hasPrefix("ecdsa-")) ? "\(w[0]) \(w[1])" : nil }
    }
    func gone(_ who: ObjectIdentifier) { watching[who] = nil }
    private func tellPhones() { for (w, k) in watching { send(w, k) } }
    private func send(_ who: ObjectIdentifier, _ key: String) {
        let p = phones.first { $0.key == key }, l = shown.filter { p?.servers.contains($0.id) == true }, hs = health
        DispatchQueue.global().async {
            let list = l.map { s -> [String: Any] in
                let k = "hostKeys.\(s.host):\(s.port)"; var keys = UserDefaults.standard.stringArray(forKey: k) ?? []
                if keys.isEmpty {
                    keys = Self.identity(s)
                    if !keys.isEmpty { UserDefaults.standard.set(keys, forKey: k) }
                }
                var gui = false; if case .ok(let p)? = hs[s.id] { gui = p.gui }
                return ["id": s.id, "name": s.title, "host": s.host, "user": s.user, "port": s.port, "keys": keys, "gui": gui]
            }
            Presenter.shared.server.tell(who, ["t": "servers", "known": p != nil, "list": list])
        }
    }
    private static func put(_ key: String, _ name: String, on s: LinuxServer) -> Bool {
        let tag = "BAEKCo-" + name.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return Shell.run("/usr/bin/ssh", quiet(s, "umask 077; mkdir -p ~/.ssh && f=~/.ssh/authorized_keys && touch $f && { grep -qF '\(key)' $f || { [ -z \"$(tail -c1 $f)\" ] || echo >> $f; echo '\(key) \(tag)' >> $f; }; } && echo done"), timeout: 15).out.contains("done")
    }
    /// 폰의 열쇠를 서버에서 뺀다. 그 줄만 지우고 나머지는 그대로 둔다
    func forget(_ p: Phone) {
        let l = all.filter { p.servers.contains($0.id) }
        DispatchQueue.global().async {
            let left = l.filter { s in !Shell.run("/usr/bin/ssh", Self.quiet(s, "f=~/.ssh/authorized_keys; t=$(mktemp) && { grep -vF '\(p.key)' $f > $t; [ $? -le 1 ]; } && cat $t > $f && rm -f $t && echo done"), timeout: 15).out.contains("done") }.map(\.id)
            DispatchQueue.main.async { if left.isEmpty { self.phones.removeAll { $0.key == p.key } } else if let i = self.phones.firstIndex(where: { $0.key == p.key }) { self.phones[i].servers = left }; self.keep(self.phones, "serverPhones"); self.tellPhones() }
        }
    }
}

/// 열려 있는 서버 하나: 웹 화면 + 터미널(pty) + 바탕화면
final class LiveServer: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private final class Weak: NSObject, WKScriptMessageHandler { weak var o: LiveServer?; func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { o?.userContentController(c, didReceive: m) } }
    let web: WKWebView
    private var s: LinuxServer, canGui: Bool, view: String
    private var tty: Int32 = -1, pid: pid_t = 0, src: DispatchSourceRead?
    private var desk: Process?, deskIn: FileHandle?, buf = Data()
    private let io = DispatchQueue(label: "server io"), wq = DispatchQueue(label: "server write")
    init(_ s: LinuxServer, gui: Bool, view: String) {
        self.s = s; canGui = gui; self.view = view
        let c = WKWebViewConfiguration(), w = Weak(); c.userContentController.add(w, name: "b"); web = WKWebView(frame: .init(x: 0, y: 0, width: 800, height: 600), configuration: c)
        super.init(); w.o = self; web.navigationDelegate = self; web.setValue(false, forKey: "drawsBackground")
        if let u = Bundle.main.url(forResource: "server", withExtension: "html") { web.loadFileURL(u, allowingReadAccessTo: u.deletingLastPathComponent()) }
    }
    /// 우리 화면만 연다
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler h: @escaping (WKNavigationActionPolicy) -> Void) { h(a.request.url?.isFileURL == true && a.navigationType == .other ? .allow : .cancel) }
    private func js(_ s: String) { web.evaluateJavaScript(s, completionHandler: nil) }
    private func state(_ k: String, _ v: String, _ m: String = "") { js("B.state('\(k)','\(v)',\(Self.q(m)))") }
    private static func q(_ s: String) -> String { String(decoding: (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8), as: UTF8.self).dropFirst().dropLast().description }
    private func begin() {
        let f = UserDefaults.standard.object(forKey: "termFont") as? Int ?? 13
        js("B.init({name:\(Self.q(s.title)),gui:\(canGui),view:'\(view)',phone:false,ko:\(!Lang.shared.english),font:\(f)})")
    }
    func name(_ n: String) { js("document.querySelector('#who b').textContent=\(Self.q(n))") }
    func gui(_ on: Bool) { guard on, !canGui else { return }; canGui = true; js("S.gui=true;document.querySelector('.seg').style.display=''") }
    func go(_ v: String) { view = v; js("go('\(v)')") }
    func focus() { web.window?.makeFirstResponder(web); js("view==='term'?term&&term.focus():ime.focus()") }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let o = m.body as? [String: Any], let t = o["t"] as? String else { return }
        switch t {
        case "ready": begin()
        case "open": o["k"] as? String == "desk" ? openDesk() : openTerm(o["c"] as? Int ?? 80, o["r"] as? Int ?? 24)
        case "in": if let d = (o["d"] as? String).flatMap({ Data(base64Encoded: $0) }) { let f = tty; if f >= 0 { wq.async { d.withUnsafeBytes { b in var i = 0; while i < b.count { let n = write(f, b.baseAddress! + i, b.count - i); if n <= 0 { break }; i += n } } } } }
        case "size": if tty >= 0 { var w = winsize(ws_row: UInt16(o["r"] as? Int ?? 24), ws_col: UInt16(o["c"] as? Int ?? 80), ws_xpixel: 0, ws_ypixel: 0); _ = ioctl(tty, TIOCSWINSZ, &w) }
        case "desk": if let d = o["d"] as? String, let h = deskIn { wq.async { try? h.write(contentsOf: Data((d + "\n").utf8)) } }
        case "close": o["k"] as? String == "desk" ? closeDesk() : closeTerm()
        case "paste": if let p = NSPasteboard.general.string(forType: .string) { js("B.paste(\(Self.q(p)))") }
        case "keep": if o["k"] as? String == "font" { UserDefaults.standard.set(o["v"], forKey: "termFont") } else if let v = o["v"] as? String { view = v; UserDefaults.standard.set(v, forKey: "serverView.\(s.id)") }
        case "back": Servers.shared.open = nil
        default: break
        }
    }
    // ---- 터미널 ----
    private func openTerm(_ c: Int, _ r: Int) {
        closeTerm()
        var w = winsize(ws_row: UInt16(r), ws_col: UInt16(c), ws_xpixel: 0, ws_ypixel: 0), fd: Int32 = -1
        let args = ["ssh", "-tt"] + Servers.base + s.target + [Servers.shell]
        var av: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
        var e = Shell.env; e["TERM"] = "xterm-256color"; e["LANG"] = e["LANG"] ?? "ko_KR.UTF-8"; for k in e.keys where k.hasPrefix("BAEKCO") { e[k] = nil }
        var ev: [UnsafeMutablePointer<CChar>?] = e.map { strdup("\($0)=\($1)") } + [nil]
        let p = forkpty(&fd, nil, nil, &w)
        if p == 0 { var f: Int32 = 3; while f < 1024 { Darwin.close(f); f += 1 }; execve("/usr/bin/ssh", &av, &ev); _exit(127) }
        av.forEach { free($0) }; ev.forEach { free($0) }
        guard p > 0 else { state("term", "err", L("터미널을 만들지 못했어요", "Could not create a terminal")); return }
        tty = fd; pid = p; var first = true, said = Data()
        let d = DispatchSource.makeReadSource(fileDescriptor: fd, queue: io); src = d
        d.setEventHandler { [weak self] in
            var b = [UInt8](repeating: 0, count: 65536); let n = read(fd, &b, b.count)
            guard n > 0 else { d.cancel(); return }
            let x = Data(b[0..<n]), s = x.base64EncodedString(); if said.count < 4000 { said.append(x) }
            DispatchQueue.main.async { guard let self, self.pid == p else { return }; if first { first = false; self.state("term", "on") }; self.js("B.term('\(s)')") }
        }
        d.setCancelHandler { [weak self] in
            var st: Int32 = 0; waitpid(p, &st, 0); Darwin.close(fd); let code = (st >> 8) & 0xff, text = String(decoding: said, as: UTF8.self)
            DispatchQueue.main.async {
                guard let self, self.pid == p else { return }; self.tty = -1; self.pid = 0; self.src = nil
                let bad = ["Permission denied", "Host key", "IDENTIFICATION", "resolve"].contains { text.contains($0) }
                code == 255 ? (bad ? self.state("term", "err", Servers.why(text)) : self.state("term", "lost")) : self.state("term", "end")
            }
        }
        d.resume()
    }
    private func closeTerm() { guard pid > 0 else { return }; let p = pid; pid = 0; tty = -1; src = nil; kill(p, SIGHUP) }
    // ---- 바탕화면 ----
    private func openDesk() {
        closeDesk()
        let b = web.bounds, w = max(1024, min(1920, Int(b.width) / 2 * 2)), h = max(700, min(1200, Int(b.height - 56) / 2 * 2))
        let p = Process(), i = Pipe(), o = Pipe(), err = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh"); p.arguments = Servers.quiet(s, Servers.desk("\(w) \(h)")); p.environment = Shell.env
        p.standardInput = i; p.standardOutput = o; p.standardError = err; buf = Data()
        _ = fcntl(i.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        o.fileHandleForReading.readabilityHandler = { [weak self, weak p] f in
            let d = f.availableData; if d.isEmpty { f.readabilityHandler = nil; return }
            DispatchQueue.main.async { guard let self, let p, self.desk === p else { return }; self.took(d) }
        }
        p.terminationHandler = { [weak self] p in
            let t = String(decoding: err.fileHandleForReading.availableData, as: UTF8.self)
            DispatchQueue.main.async { guard let self, self.desk === p else { return }; self.desk = nil; self.deskIn = nil; if p.terminationStatus == 255, !t.contains("Permission denied") { self.state("desk", "lost") } else { dlog("desk ended \(p.terminationStatus)"); self.state("desk", "err", Servers.why(t)) } }
        }
        do { try p.run(); desk = p; deskIn = i.fileHandleForWriting } catch { state("desk", "err", error.localizedDescription) }
    }
    private func took(_ d: Data) {
        buf.append(d); var at = buf.startIndex
        while buf.endIndex - at >= 4 {
            let n = Int(buf[at..<(at + 4)].reduce(0) { $0 << 8 | UInt32($1) }); guard buf.endIndex - at >= 4 + n else { break }
            js("B.desk('\(buf[(at + 4)..<(at + 4 + n)].base64EncodedString())')"); at += 4 + n
        }
        if at > buf.startIndex { buf = Data(buf[at...]) }
    }
    private func closeDesk() { guard let p = desk else { return }; desk = nil; let h = deskIn; deskIn = nil; wq.async { try? h?.close() }; DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { if p.isRunning { p.terminate() } } }
    func close() { closeTerm(); closeDesk(); web.configuration.userContentController.removeAllScriptMessageHandlers(); web.removeFromSuperview() }
}
struct LiveServerView: NSViewRepresentable {
    let live: LiveServer
    func makeNSView(context: Context) -> NSView { let v = NSView(); put(v); return v }
    func updateNSView(_ v: NSView, context: Context) { put(v) }
    private func put(_ v: NSView) { guard live.web.superview !== v else { return }; v.subviews.forEach { $0.removeFromSuperview() }; live.web.frame = v.bounds; live.web.autoresizingMask = [.width, .height]; v.addSubview(live.web); DispatchQueue.main.async { live.focus() } }
}

// MARK: 화면
struct ServersView: View {
    @ObservedObject private var m = Servers.shared
    @State private var adding = false
    @ObservedObject private var cloud = Cloud.shared
    @ObservedObject private var me = Account.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Header(title: L("서버", "Servers"), sub: L("랩 서버에 바로 들어가기. 터미널과 바탕화면을 오갈 수 있어요", "Jump into your lab servers, by terminal or desktop")) {
                HStack(spacing: 8) {
                    Button { m.check() } label: { HStack(spacing: 6) { if m.busy.isEmpty { Image(systemName: "arrow.clockwise") } else { ProgressView().controlSize(.small).frame(width: 14, height: 14) }; Text(L("새로고침", "Refresh")) } }.buttonStyle(Soft()).disabled(!m.busy.isEmpty).keyboardShortcut("r", modifiers: .command)
                    Button { adding = true } label: { Label(L("서버 추가", "Add server"), systemImage: "plus") }.buttonStyle(Soft())
                }
            }
            ForEach(cloud.waiting) { d in
                Panel {
                    HStack(spacing: 14) {
                        Image(systemName: "iphone.gen3.badge.play").font(.system(size: 24)).foregroundStyle(Color.accent).frame(width: 34)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L("‘\(d.name)’이(가) 접속을 기다려요", "“\(d.name)” is waiting for access")).font(.system(size: 15, weight: .bold))
                            Text(L("같은 계정으로 로그인한 기기예요. 폰에 보이는 숫자가 \(Servers.code(d.pubkey)) 이면 허용하세요.", "Signed in with your account. Allow it if the phone shows \(Servers.code(d.pubkey)).")).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button(L("거절", "Decline")) { cloud.refuse(d) }.buttonStyle(Soft()); Button(L("허용", "Allow")) { cloud.allow(d) }.buttonStyle(Solid())
                    }
                }
            }
            if m.shown.isEmpty { Empty2() }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) { ForEach(m.shown) { ServerCard(s: $0) } }
            if me.ready { syncLine }
            phones
            let hid = m.all.filter(\.hidden).count
            if hid > 0 { Button(L("숨긴 서버 \(hid)개 다시 보기", "Show \(hid) hidden")) { m.unhide(); m.check() }.buttonStyle(.link).font(.system(size: 13)) }
        }.task { m.reload(); m.check(force: false); while !Task.isCancelled { try? await Task.sleep(nanoseconds: 20_000_000_000); m.check() } }.sheet(isPresented: $adding) { AddServer() }
    }
    @ViewBuilder private var syncLine: some View {
        HStack(spacing: 8) {
            Image(systemName: me.me == nil ? "icloud.slash" : cloud.state == .failed ? "exclamationmark.icloud" : "checkmark.icloud").foregroundStyle(.secondary)
            if me.me == nil { Text(L("로그인하면 이 목록이 폰과 다른 맥에도 그대로 나와요", "Sign in to see this list on your phone and other Macs")).font(.system(size: 13)).foregroundStyle(.secondary); Button(L("Google로 로그인", "Sign in with Google")) { me.signIn() }.buttonStyle(Solid()) }
            else { Text(cloud.state == .failed ? L("지금은 계정과 동기화하지 못했어요. 곧 다시 해 볼게요", "Could not sync with your account. Trying again soon") : L("\(me.me!.email) 계정과 동기화돼요", "Synced with \(me.me!.email)")).font(.system(size: 13)).foregroundStyle(.secondary) }
        }
    }
    private func Empty2() -> some View { Panel { Text(L("아직 서버가 없어요. [서버 추가]를 누르거나 ~/.ssh/config 에 적으면 여기에 나와요.", "No servers yet. Press Add server, or list them in ~/.ssh/config.")).font(.system(size: 13.5)).foregroundStyle(.secondary) } }
    private var phones: some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("폰에서도 접속하기", "Connect from your phone")).font(.system(size: 17, weight: .bold))
                Text(L("폰의 BAEKCo에서 같은 구글 계정으로 로그인하면 서버 목록이 저절로 나와요. 처음 한 번만 여기서 허용하면 되고, 그다음에는 맥이 꺼져 있어도 돼요.", "Sign in to BAEKCo on the phone with the same Google account and your servers appear. Allow it here once, and it works even when this Mac is off.")).font(.system(size: 13.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(m.phones) { p in
                    Divider()
                    HStack { Image(systemName: "iphone.gen3").frame(width: 22); VStack(alignment: .leading, spacing: 2) { Text(p.name).font(.system(size: 14, weight: .semibold)); Text(L("서버 \(p.servers.count)곳에 등록됨", "Registered on \(p.servers.count) servers")).font(.system(size: 12)).foregroundStyle(.secondary) }; Spacer(); AskButton(L("등록 해제", "Remove"), ask: L("‘\(p.name)’의 등록을 해제할까요?", "Remove “\(p.name)”?"), sub: L("이 폰에서는 더 이상 서버에 접속할 수 없어요.", "It will no longer be able to connect to your servers.")) { m.forget(p) } }
                }
            }
        }
    }
}
/// 지우기처럼 되돌리기 어려운 버튼: 누르면 한 번 더 묻는다
struct AskButton: View {
    let t: String, q: String, sub: String, go: () -> Void
    init(_ t: String, ask: String, sub: String, go: @escaping () -> Void) { self.t = t; q = ask; self.sub = sub; self.go = go }
    @State private var on = false
    var body: some View { Button(t) { on = true }.buttonStyle(Danger()).alert(q, isPresented: $on) { Button(t, role: .destructive, action: go); Button(L("취소", "Cancel"), role: .cancel) {} } message: { Text(sub) } }
}
struct ServerCard: View {
    let s: LinuxServer
    @ObservedObject private var m = Servers.shared
    @State private var editing = false
    @State private var name = ""
    @State private var asking = false
    @FocusState private var focus: Bool
    private var p: Probe? { if case .ok(let p)? = m.health[s.id] { return p }; return nil }
    private func save() { m.rename(s.id, name); editing = false }
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 8) {
                    if editing {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField(s.alias.isEmpty ? s.host : s.alias, text: $name).textFieldStyle(.roundedBorder).focused($focus).onSubmit(save).onExitCommand { editing = false }
                            HStack { Button(L("취소", "Cancel")) { editing = false }.buttonStyle(Soft()); Button(L("저장", "Save"), action: save).buttonStyle(Solid()) }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) { Circle().fill(p != nil ? Color.green : Color.primary.opacity(0.25)).frame(width: 9, height: 9); Text(s.title).font(.system(size: 18, weight: .bold)).lineLimit(1) }
                            Text(s.line).font(.system(size: 12.5).monospaced()).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Menu {
                            Button(L("이름 바꾸기", "Rename")) { name = s.nick; editing = true; focus = true }
                            Button(L("터미널 앱에서 열기", "Open in Terminal app")) { terminalApp() }
                            if m.live[s.id] != nil { Button(L("접속 끊기", "Disconnect")) { m.close(s.id) } }
                            Divider(); Button(s.fromConfig ? L("목록에서 숨기기", "Hide from list") : L("삭제", "Delete"), role: .destructive) { s.fromConfig ? m.remove(s) : (asking = true) }
                        } label: { Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold)).frame(width: 30, height: 26).contentShape(Rectangle()) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(L("\(s.title) 더 보기", "More for \(s.title)"))
                    }
                }
                status
                HStack(spacing: 8) {
                    Button { m.show(s, "term") } label: { Label(L("터미널", "Terminal"), systemImage: "terminal").frame(maxWidth: .infinity) }.buttonStyle(Solid())
                    if p?.gui == true { Button { m.show(s, "desk") } label: { Label(L("바탕화면", "Desktop"), systemImage: "display").frame(maxWidth: .infinity) }.buttonStyle(Soft()) }
                }
            }
        }.alert(L("‘\(s.title)’을(를) 삭제할까요?", "Delete “\(s.title)”?"), isPresented: $asking) { Button(L("삭제", "Delete"), role: .destructive) { m.remove(s) }; Button(L("취소", "Cancel"), role: .cancel) {} } message: { Text(L("이 목록에서만 지워져요. 서버는 그대로예요.", "It is removed from this list only. The server is untouched.")) }
    }
    @ViewBuilder private var status: some View {
        switch m.health[s.id] ?? .unknown {
        case .unknown, .checking: HStack(spacing: 8) { ProgressView().controlSize(.small); Text(L("확인하는 중", "Checking")) }.font(.system(size: 13)).foregroundStyle(.secondary)
        case .down(let w): Text(w).font(.system(size: 13)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        case .ok(let p):
            VStack(alignment: .leading, spacing: 8) {
                if p.gpus.isEmpty { Text(L("접속 가능", "Online")).font(.system(size: 13, weight: .medium)) }
                else if p.gpus.allSatisfy({ $0.use == nil }) {
                    Text(p.gpus.count == 1 ? p.gpus[0].name : "\(p.gpus[0].name) × \(p.gpus.count)").font(.system(size: 13, weight: .medium))
                    Text(p.note == "reboot" ? L("서버를 재부팅하면 GPU 사용량이 보여요 (드라이버가 업데이트됨)", "GPU usage appears after the server restarts (its driver was updated)") : L("GPU 사용량을 읽을 수 없어요", "GPU usage is unavailable")).font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                } else {
                    let free = p.gpus.filter(\.free).count, names = Set(p.gpus.map(\.name))
                    HStack(alignment: .firstTextBaseline) { Text(p.gpus.count == 1 ? (free == 1 ? L("GPU 비어 있음", "GPU is free") : L("GPU 사용 중", "GPU in use")) : L("GPU \(p.gpus.count)장 중 \(free)장 비어 있음", "\(free) of \(p.gpus.count) GPUs free")).font(.system(size: 13, weight: .semibold)); Spacer(); if names.count == 1 { Text(names.first!).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1) } }
                    ForEach(p.gpus.indices, id: \.self) { GpuRow(g: p.gpus[$0], n: $0, one: p.gpus.count == 1) }
                }
                Text("CPU \(min(100, Int(p.load / Double(max(1, p.cpus)) * 100)))%" + ((p.ram ?? 0) > 0 ? L(" · 메모리 ", " · Memory ") + "\((p.ramUsed ?? 0) / 1024)/\(p.ram! / 1024) GB" : "")).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
    private func terminalApp() {
        let c = (["ssh"] + s.target).joined(separator: " ")
        DispatchQueue.global().async { Shell.run("/usr/bin/osascript", ["-e", "tell application \"Terminal\"\nactivate\ndo script \"\(c)\"\nend tell"], timeout: 8) }
    }
}
struct AddServer: View {
    @Environment(\.dismiss) private var dismiss
    @State private var nick = ""
    @State private var host = ""
    @State private var user = ""
    @State private var port = "22"
    @State private var bad = false
    private func field(_ t: String, _ hint: String, _ b: Binding<String>) -> some View { VStack(alignment: .leading, spacing: 5) { Text(t).font(.system(size: 13, weight: .semibold)); TextField(hint, text: b).textFieldStyle(.roundedBorder) } }
    /// "user@host -p 22" 처럼 붙여 넣어도 알아듣는다
    private func split() {
        var w = host.trimmingCharacters(in: .whitespaces).split(separator: " ").map(String.init); if w.first == "ssh" { w.removeFirst() }
        if let i = w.firstIndex(of: "-p"), i + 1 < w.count { port = w[i + 1]; w.removeSubrange(i...(i + 1)) }
        if let h = w.first { let p = h.split(separator: "@", maxSplits: 1).map(String.init); if p.count == 2 { user = p[0]; host = p[1] } else { host = h } }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("서버 추가", "Add server")).font(.system(size: 20, weight: .bold))
            field(L("이름", "Name"), L("예: 랩실 리눅스 1번", "e.g. Lab Linux 1"), $nick)
            field(L("주소", "Address"), L("예: 203.0.113.10 또는 ssh 명령 붙여넣기", "e.g. 203.0.113.10, or paste an ssh command"), $host).onChange(of: host) { h in if h.contains("@") || h.hasPrefix("ssh ") { split() } }
            HStack(spacing: 12) { field(L("사용자", "User"), "ubuntu", $user); field(L("포트", "Port"), "22", $port).frame(width: 90) }
            if bad { Text(L("주소, 사용자, 포트를 확인해 주세요", "Check the address, user and port")).font(.system(size: 13)).foregroundStyle(.orange) }
            HStack { Spacer(); Button(L("취소", "Cancel")) { dismiss() }.buttonStyle(Soft()).keyboardShortcut(.cancelAction)
                Button(L("추가", "Add")) { if Servers.shared.add(nick.trimmingCharacters(in: .whitespaces), host.trimmingCharacters(in: .whitespaces), user.trimmingCharacters(in: .whitespaces), Int(port) ?? 0) { dismiss() } else { bad = true } }.buttonStyle(Solid()).keyboardShortcut(.defaultAction).disabled(host.isEmpty || user.isEmpty) }
        }.padding(24).frame(width: 400)
    }
}
/// GPU 한 장: 막대는 연산 사용률, 글자는 사용률과 메모리
struct GpuRow: View {
    let g: Probe.Gpu, n: Int, one: Bool
    var body: some View {
        let use = g.use ?? 0, who = (g.who ?? []).joined(separator: ", ")
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                if !one { Text("\(g.i ?? n)").font(.system(size: 11.5, weight: .bold)).foregroundStyle(.secondary).frame(width: 12, alignment: .leading) }
                GeometryReader { r in ZStack(alignment: .leading) { Capsule().fill(Color.primary.opacity(0.1)); Capsule().fill(use > 90 ? Color.orange : Color.accent).frame(width: use > 0 ? max(6, r.size.width * Double(use) / 100) : 0) } }.frame(height: 6)
                Text(g.free ? L("비어 있음", "Free") : "\(use)% · \((g.mem ?? 0) / 1024)/\((g.total ?? 0) / 1024) GB").font(.system(size: 11.5, weight: g.free ? .regular : .medium)).foregroundStyle(g.free ? .secondary : .primary).monospacedDigit().frame(width: 104, alignment: .trailing)
            }
            if !g.free && !who.isEmpty { Text(who).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).padding(.leading, one ? 0 : 20) }
        }.help("\(g.name) · \(use)% · \(g.mem ?? 0)/\(g.total ?? 0) MB" + (g.temp.map { " · \($0)°C" } ?? "")).accessibilityElement(children: .combine)
    }
}
