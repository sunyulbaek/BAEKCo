import AppKit
// 대본·보조 화면을 보내는 작은 웹 서버. 켜져 있을 때만 열리고, 주소에 든 열쇠(k)가 맞아야 응답한다.
import CryptoKit
import Foundation
import Network
import CoreVideo

final class Server {
    private(set) var port: UInt16 = 8790
    let token = UserDefaults.standard.string(forKey: "token") ?? Server.key("token")
    /// 놀러 온 친구에게 주는 열쇠. 조이스틱만 열리고 대본·화면은 볼 수 없다
    private(set) var guest = UserDefaults.standard.string(forKey: "guest") ?? Server.key("guest")
    private static func key(_ n: String) -> String {
        let c = Array("abcdefghjkmnpqrstuvwxyz23456789"); var g = SystemRandomNumberGenerator()
        let t = String((0..<12).map { _ in c.randomElement(using: &g)! }); UserDefaults.standard.set(t, forKey: n); return t
    }
    /// 열쇠를 바꾸고 예전 QR 로 들어온 폰을 모두 내보낸다
    func renewGuest() { let t = Self.key("guest"); q.async { self.guest = t; self.closeWeb() } }
    var padsOn = false { didSet { let on = padsOn; q.async { self.guests = on; if !on { self.closeWeb(); PadHub.shared.removeAll() } } } }
    private var guests = false, sockets: [ObjectIdentifier: WebSocket] = [:]
    private func closeWeb() { sockets.values.forEach { $0.watch(nil); GameCast.shared.want(ObjectIdentifier($0.c), false); $0.c.cancel() }; sockets = [:]; PadHub.shared.removeAll(webOnly: true) }
    var onCommand: ((String) -> Void)?, onViewers: ((Int) -> Void)?
    private var listener: NWListener?
    private let q = DispatchQueue(label: "server", qos: .userInteractive)
    private final class Client { let c: NWConnection; let screen: Bool; var busy = false, stale = false; init(_ c: NWConnection, _ s: Bool) { self.c = c; screen = s } }
    private var clients: [ObjectIdentifier: Client] = [:]
    private(set) lazy var app = AppLink(q)
    private var last = Data(), frame: Data?, beat: DispatchSourceTimer?
    private static let encoder = JSONEncoder()

    func start(_ done: @escaping (Bool) -> Void) { listen(port, tries: 10, done) }
    private func listen(_ p: UInt16, tries: Int, announce: Bool = true, _ done: @escaping (Bool) -> Void) {
        let opt = NWProtocolTCP.Options(); opt.noDelay = true
        let par = NWParameters(tls: nil, tcp: opt); par.allowLocalEndpointReuse = true
        guard tries > 0, let l = try? NWListener(using: par, on: .init(rawValue: p)!) else { DispatchQueue.main.async { done(false) }; return }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.stateUpdateHandler = { [weak self] s in
            switch s {
            case .ready: self?.port = p; dlog("script server :\(p)"); DispatchQueue.main.async { done(true) }
            case .failed(let e):
                l.cancel(); dlog("server :\(p) \(e)")
                // 알림(Bonjour)만 거절된 경우: 같은 포트로 알림 없이 계속한다. 폰은 아는 주소나 [다시 찾기]로 들어온다
                if announce, case .dns = e { self?.q.asyncAfter(deadline: .now() + 0.3) { self?.listen(p, tries: tries, announce: false, done) } } else { self?.listen(p + 1, tries: tries - 1, announce: announce, done) }
            default: break
            }
        }
        // 같은 Wi-Fi 의 폰 앱에게 '여기 있어요' 알리기. 열쇠는 싣지 않고, 이미 짝이 된 폰만 알아볼 표식을 싣는다
        if announce { l.service = .init(name: MAC_NAME, type: "_baekco._tcp", txtRecord: NWTXTRecord(["id": tag])) }
        listener = l; l.start(queue: q)
        q.async {
            self.beat?.cancel()
            let t = DispatchSource.makeTimerSource(queue: self.q); t.schedule(deadline: .now() + 10, repeating: 10)
            t.setEventHandler { for k in self.clients.values where !k.screen { self.write(k, Data(": hi\n\n".utf8)) } }
            t.resume(); self.beat = t
        }
    }
    func stop() {
        let l = listener; listener = nil
        q.asyncAfter(deadline: .now() + 0.3) {      // '꺼짐' 안내가 전달된 뒤 닫기
            l?.cancel(); if self.listener != nil { return }      // 그새 다시 켰다
            self.closeWeb(); self.beat?.cancel(); self.beat = nil
            self.clients.values.forEach { $0.c.cancel() }; self.clients = [:]; self.frame = nil; self.app.closeAll()
        }
    }
    func push(_ s: Slide) {
        guard let j = try? Self.encoder.encode(s) else { return }
        q.async {
            self.app.push(slide: j)
            self.last = Data("data: ".utf8) + j + Data("\n\n".utf8)
            for k in self.clients.values where !k.screen { self.write(k, self.last) }
        }
    }
    func push(jpeg: Data?) {
        q.async {
            self.frame = jpeg
            guard jpeg != nil else { for (i, k) in self.clients where k.screen { k.c.cancel(); self.clients[i] = nil }; return }
            for k in self.clients.values where k.screen { self.sendFrame(k) }
        }
    }
    var wantsFrames: Bool { q.sync { clients.values.contains { $0.screen } } }
    var wantsVideo: Bool { q.sync { app.wantsVideo } }
    func push(video px: CVPixelBuffer?) { q.async { self.app.push(frame: px) } }
    func push(info d: Data) { q.async { self.app.push(info: d) } }
    // 게임 화면
    var queue: DispatchQueue { q }
    /// 연결된 폰(앱과 웹)과 그 조이스틱 id
    func clients(_ done: @escaping ([ObjectIdentifier: String?]) -> Void) { q.async { let l = self.app.pads.merging(self.sockets.mapValues(\.id)) { a, _ in a }; DispatchQueue.main.async { done(l) } } }
    func watch(_ id: ObjectIdentifier, _ p: VideoPipe?, _ s: StillPipe?) { q.async { if let k = self.app.client(id), k.game { k.watch(p) } else if let w = self.sockets[id], w.game { w.watch(s) } } }
    func track(_ id: ObjectIdentifier, _ p: VideoPipe?) { q.async { if let k = self.app.client(id), k.track { k.watch(p) } } }
    func cursor(_ id: ObjectIdentifier, _ d: Data) { q.async { self.app.client(id)?.send("U", d) } }
    func tell(_ id: ObjectIdentifier, _ o: [String: Any]) { if let d = try? JSONSerialization.data(withJSONObject: o) { q.async { if let w = self.sockets[id] { w.send(d) } else { self.app.client(id)?.send("K", d) } } } }

    private var tag: String { SHA256.hash(data: Data("baekco-find:\(token)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }
    private func accept(_ c: NWConnection) {
        c.stateUpdateHandler = { [weak self] s in
            switch s { case .failed, .cancelled: self?.drop(c); default: break }
        }
        c.start(queue: q); read(c, Data())
    }
    private func drop(_ c: NWConnection) {
        if clients.removeValue(forKey: ObjectIdentifier(c)) != nil { count() }
        if let w = sockets.removeValue(forKey: ObjectIdentifier(c)) { w.watch(nil); GameCast.shared.want(ObjectIdentifier(c), false); PadHub.shared.lost(ObjectIdentifier(c)) }
        if app.drop(c) { count(); DispatchQueue.main.async { PenInput.shared.release() } }
    }
    private func count() { let n = clients.values.filter { !$0.screen }.count + app.count; DispatchQueue.main.async { self.onViewers?(n) } }
    private func read(_ c: NWConnection, _ got: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] d, _, end, err in
            guard let self else { return }
            let all = got + (d ?? Data())
            if all.range(of: Data("\r\n\r\n".utf8)) != nil { self.route(c, String(decoding: all, as: UTF8.self)) }
            else if end || err != nil || all.count > 16384 { c.cancel() } else { self.read(c, all) }
        }
    }
    private func route(_ c: NWConnection, _ req: String) {
        let first = req.split(separator: "\r\n").first?.split(separator: " ") ?? []
        guard first.count >= 2, let u = URLComponents(string: String(first[1])) else { c.cancel(); return }
        func arg(_ n: String) -> String? { u.queryItems?.first { $0.name == n }?.value }
        func file(_ n: String, _ e: String, _ type: String) {
            guard let p = Bundle.main.url(forResource: n, withExtension: e), let d = try? Data(contentsOf: p) else { return reply(c, "404 Not Found", "text/plain", Data()) }
            reply(c, "200 OK", type, d)
        }
        if let n = arg("ask") {                     // 손님 폰의 허용 화면. 번호를 아는 그 폰만
            guard n == "1" || Consent.shared.info(n) != nil || u.path == "/ask" else { return reply(c, "404 Not Found", "text/plain", Data()) }
            switch (String(first[0]), u.path) {
            case ("GET", "/ask"): file("ask", "html", "text/html; charset=utf-8")
            case ("GET", "/tiger.png"): file("tiger", "png", "image/png")
            case ("GET", "/ask/state"): if let d = Consent.shared.info(n) { reply(c, "200 OK", "application/json", d) } else { reply(c, "404 Not Found", "text/plain", Data()) }
            case ("POST", "/ask"):
                if let a: Consent.Answer = ["yes": .yes, "no": .no, "stop": .stop][arg("r") ?? ""] { DispatchQueue.main.async { Consent.shared.answer(n, a); self.q.async { self.reply(c, "204 No Content", "text/plain", Data()) } } }
                else { reply(c, "400 Bad Request", "text/plain", Data()) }
            default: reply(c, "404 Not Found", "text/plain", Data())
            }
            return
        }
        if let g = arg("g") {                       // 손님: 조이스틱에 필요한 것만
            guard guests, g == guest else { return reply(c, "403 Forbidden", "text/html; charset=utf-8", Data("<meta charset=utf-8><meta name=viewport content='width=device-width'><body style='font:18px sans-serif;padding:40px;background:#0b0b0d;color:#fff'>초대가 끝났어요. 맥의 BAEKCo에서 QR을 다시 찍어 주세요.<br><br>This invite has ended. Scan the new code in BAEKCo.".utf8)) }
            switch (String(first[0]), u.path) {
            case ("GET", "/pad"): file("pad", "html", "text/html; charset=utf-8")
            case ("GET", "/tiger.png"): file("tiger", "png", "image/png")
            case ("GET", "/awake.mp4"): file("awake", "mp4", "video/mp4")
            case ("GET", "/pad/ws"):
                guard let key = req.components(separatedBy: "\r\n").first(where: { $0.lowercased().hasPrefix("sec-websocket-key:") })?.dropFirst(18).trimmingCharacters(in: .whitespaces), sockets.count < PadHub.limit * 2 else { c.cancel(); return }
                let w = WebSocket(c), me = ObjectIdentifier(c); sockets[me] = w
                w.open(key) { [weak w] t in
                    guard let w else { return }
                    if let b = UInt32(t) { if let id = w.id { PadHub.shared.state(id, b, owner: me) } }
                    else if t.hasPrefix("p") { w.send(Data("{\"t\":\"pong\",\"at\":\"\(t.dropFirst().prefix(20).filter { $0.isNumber || $0 == "." })\"}".utf8)) }
                    else if t.hasPrefix("a"), let n = UInt32(t.dropFirst()) { w.pipe?.got(w, n) }
                    else if t == "v1" || t == "v0" { w.game = t == "v1"; if !w.game { w.watch(nil) }; GameCast.shared.want(me, w.game) }
                    else if t == "x" { if let id = w.id { PadHub.shared.leave(id, owner: me) } }
                    else if let o = (try? JSONSerialization.jsonObject(with: Data(t.utf8))) as? [String: Any], let id = o["id"] as? String {
                        if PadHub.shared.join("web-" + id, o["name"] as? String ?? "", web: true, owner: me, send: { [weak w] in w?.send($0) }) { w.id = "web-" + id; if w.game { GameCast.shared.refresh() } }
                        else { w.send(Data("{\"t\":\"full\"}".utf8)) }
                    }
                }
            default: reply(c, "404 Not Found", "text/plain", Data())
            }
            return
        }
        if u.path == "/hi" { return reply(c, "200 OK", "application/json", (try? JSONSerialization.data(withJSONObject: ["id": tag, "name": MAC_NAME])) ?? Data()) }
        if u.path == "/pair" {                      // 처음 보는 폰: 맥에서 [허용]을 눌러야만 열쇠를 준다
            guard let n = arg("name"), let code = arg("code"), code.count == 4, code.allSatisfy(\.isNumber) else { return reply(c, "400 Bad Request", "text/plain", Data()) }
            let from = c.peer ?? "?"
            DispatchQueue.main.async {
                PairAsk.shared.ask(n, code, from) { ok in
                    let d = ok ? try? JSONSerialization.data(withJSONObject: ["k": self.token, "hosts": Presenter.shared.hosts.joined(separator: ",")]) : nil
                    self.q.async { if let d { self.reply(c, "200 OK", "application/json", d) } else { self.reply(c, "403 Forbidden", "text/plain", Data()) } }
                }
            }
            return
        }
        guard arg("k") == token else {
            return reply(c, "403 Forbidden", "text/html; charset=utf-8", Data("<meta charset=utf-8><meta name=viewport content='width=device-width'><body style='font:18px sans-serif;padding:40px'>맥의 BAEKCo에서 QR을 다시 찍어 주세요.<br><br>Scan the code in BAEKCo again.".utf8))
        }
        if u.path == "/tunnel" {                    // 폰이 직접 닿지 못하는 서버로 가는 길. 목록에 있는 서버만
            let id = arg("s") ?? ""
            DispatchQueue.main.async {
                let t = Servers.shared.shown.first { $0.key == id }
                self.q.async { if let t, let p = NWEndpoint.Port(rawValue: UInt16(clamping: t.port)) { Tunnel(c, NWConnection(host: .init(t.host), port: p, using: .tcp)).start(self.q) } else { self.reply(c, "404 Not Found", "text/plain", Data()) } }
            }
            return
        }
        switch (String(first[0]), u.path) {
        case ("GET", "/"): file("presenter", "html", "text/html; charset=utf-8")
        case ("GET", "/tiger.png"): file("tiger", "png", "image/png")
        case ("GET", "/awake.mp4"): file("awake", "mp4", "video/mp4")
        case ("GET", "/app"): app.attach(c); count(); if let h = c.peer { DispatchQueue.main.async { DeviceManager.shared.hint(h) } }
        case ("GET", "/events"):
            let k = Client(c, false); clients[ObjectIdentifier(c)] = k; count(); watchClose(c)
            write(k, head("200 OK", "text/event-stream; charset=utf-8", nil) + Data("retry: 800\n\n".utf8) + last)
        case ("GET", "/screen"):
            guard frame != nil else { return reply(c, "404 Not Found", "text/plain", Data()) }
            let k = Client(c, true); clients[ObjectIdentifier(c)] = k; watchClose(c)
            write(k, head("200 OK", "multipart/x-mixed-replace; boundary=f", nil) + Data("--f\r\n".utf8)); sendFrame(k)
        case ("POST", "/cmd"):
            if let a = arg("a") { DispatchQueue.main.async { self.onCommand?(a) } }
            reply(c, "204 No Content", "text/plain", Data())
        default: reply(c, "404 Not Found", "text/plain", Data())
        }
    }
    private func watchClose(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] _, _, end, err in
            if end || err != nil { c.cancel(); self?.drop(c) } else { self?.watchClose(c) }
        }
    }
    private func head(_ st: String, _ type: String, _ len: Int?) -> Data {
        Data("HTTP/1.1 \(st)\r\nContent-Type: \(type)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\n\(len.map { "Content-Length: \($0)\r\n" } ?? "")Connection: close\r\n\r\n".utf8)
    }
    private func reply(_ c: NWConnection, _ st: String, _ type: String, _ body: Data) {
        c.send(content: head(st, type, body.count) + body, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in c.cancel() })
    }
    private func write(_ k: Client, _ d: Data) { k.c.send(content: d, completion: .contentProcessed { [weak self] e in if e != nil { self?.drop(k.c) } }) }
    /// 느린 기기는 중간 화면을 건너뛰고 항상 가장 최근 화면을 받는다
    private func sendFrame(_ k: Client) {
        guard let f = frame else { return }
        if k.busy { k.stale = true; return }
        k.busy = true; k.stale = false
        // 브라우저는 다음 경계를 봐야 그림을 그리므로 경계를 뒤에 붙여 보낸다
        let d = Data("Content-Type: image/jpeg\r\nContent-Length: \(f.count)\r\n\r\n".utf8) + f + Data("\r\n--f\r\n".utf8)
        k.c.send(content: d, completion: .contentProcessed { [weak self] e in
            k.busy = false
            if e != nil { self?.drop(k.c) } else if k.stale { self?.sendFrame(k) }
        })
    }
}

extension NWConnection {
    /// 상대의 IPv4 주소
    var peer: String? { guard case .hostPort(let h, _) = endpoint else { return nil }; return "\(h)".split(separator: "%").first.map { $0.replacingOccurrences(of: "::ffff:", with: "") } }
}
/// 처음 연결하려는 폰을 맥에서 허락하기
final class PairAsk {
    static let shared = PairAsk()
    private var busy = false, refused: [String: Date] = [:]
    func ask(_ name: String, _ code: String, _ from: String, _ done: @escaping (Bool) -> Void) {
        let n = String(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.map(Character.init).prefix(30))
        guard !busy, -(refused[from]?.timeIntervalSinceNow ?? -999) > 60 else { return done(false) }
        busy = true; dlog("pair asked")
        let a = NSAlert(); a.messageText = L("‘\(n)’을(를) 연결할까요?", "Connect “\(n)”?")
        a.informativeText = L("폰에 보이는 숫자가 \(code) 인지 확인하세요. 허용하면 이 폰이 발표 대본, 보조 모니터, 조이스틱을 쓸 수 있어요.", "Check that the phone shows \(code). If allowed, it can use the script, second display and controller.")
        a.addButton(withTitle: L("허용", "Allow")); a.addButton(withTitle: L("거절", "Decline")).keyEquivalent = "\u{1b}"; a.buttons[0].keyEquivalent = ""
        NSApp.activate(ignoringOtherApps: true)
        let t = Timer(timeInterval: 35, repeats: false) { _ in NSApp.abortModal() }; RunLoop.main.add(t, forMode: .common)
        let r = a.runModal(); t.invalidate(); a.window.orderOut(nil); busy = false
        if r == .alertSecondButtonReturn { refused[from] = Date() }
        dlog("pair \(r == .alertFirstButtonReturn ? "allowed" : "not allowed")"); done(r == .alertFirstButtonReturn)
    }
}
/// 두 연결을 잇는 통로. 내용은 SSH로 암호화돼 있어 맥도 읽을 수 없다
final class Tunnel {
    private let a: NWConnection, b: NWConnection; private var me: Tunnel?, on = false
    init(_ a: NWConnection, _ b: NWConnection) { self.a = a; self.b = b }
    func start(_ q: DispatchQueue) {
        me = self
        b.stateUpdateHandler = { [weak self] s in
            guard let self else { return }
            switch s {
            case .ready: guard !self.on else { return }; self.on = true
                self.a.send(content: Data("HTTP/1.1 101 Switching Protocols\r\nUpgrade: baekco\r\nConnection: Upgrade\r\n\r\n".utf8), completion: .contentProcessed { _ in }); self.pump(self.a, self.b); self.pump(self.b, self.a)
            case .failed, .cancelled: self.end()
            default: break
            }
        }
        b.start(queue: q); q.asyncAfter(deadline: .now() + 8) { [weak self] in if let self, !self.on { self.end() } }
    }
    private func pump(_ x: NWConnection, _ y: NWConnection) {
        x.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] d, _, end, err in
            guard let self, self.me != nil else { return }
            if let d, !d.isEmpty { y.send(content: d, completion: .contentProcessed { [weak self] e in guard let self else { return }; if e != nil || end { self.end() } else { self.pump(x, y) } }) } else { self.end() }
        }
    }
    private func end() { guard me != nil else { return }; a.cancel(); b.cancel(); me = nil }
}
