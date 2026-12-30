// 대본·보조 화면을 보내는 작은 웹 서버. 켜져 있을 때만 열리고, 주소에 든 열쇠(k)가 맞아야 응답한다.
import Foundation
import Network

final class Server {
    private(set) var port: UInt16 = 8790
    let token: String = {
        if let t = UserDefaults.standard.string(forKey: "token") { return t }
        let c = Array("abcdefghjkmnpqrstuvwxyz23456789"); var g = SystemRandomNumberGenerator()
        let t = String((0..<12).map { _ in c.randomElement(using: &g)! }); UserDefaults.standard.set(t, forKey: "token"); return t
    }()
    var onCommand: ((String) -> Void)?, onViewers: ((Int) -> Void)?
    private var listener: NWListener?
    private let q = DispatchQueue(label: "server", qos: .userInteractive)
    private final class Client { let c: NWConnection; let screen: Bool; var busy = false, stale = false; init(_ c: NWConnection, _ s: Bool) { self.c = c; screen = s } }
    private var clients: [ObjectIdentifier: Client] = [:]
    private var last = Data(), frame: Data?, beat: DispatchSourceTimer?
    private static let encoder = JSONEncoder()

    func start(_ done: @escaping (Bool) -> Void) { listen(port, tries: 10, done) }
    private func listen(_ p: UInt16, tries: Int, _ done: @escaping (Bool) -> Void) {
        let opt = NWProtocolTCP.Options(); opt.noDelay = true
        let par = NWParameters(tls: nil, tcp: opt); par.allowLocalEndpointReuse = true
        guard tries > 0, let l = try? NWListener(using: par, on: .init(rawValue: p)!) else { DispatchQueue.main.async { done(false) }; return }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.stateUpdateHandler = { [weak self] s in
            switch s {
            case .ready: self?.port = p; dlog("script server :\(p)"); DispatchQueue.main.async { done(true) }
            case .failed: l.cancel(); self?.listen(p + 1, tries: tries - 1, done)
            default: break
            }
        }
        listener = l; l.start(queue: q)
        q.async {
            self.beat?.cancel()
            let t = DispatchSource.makeTimerSource(queue: self.q); t.schedule(deadline: .now() + 10, repeating: 10)
            t.setEventHandler { for k in self.clients.values where !k.screen { self.write(k, Data(": hi\n\n".utf8)) } }
            t.resume(); self.beat = t
        }
    }
    func stop() {
        q.asyncAfter(deadline: .now() + 0.3) {      // '꺼짐' 안내가 전달된 뒤 닫기
            self.listener?.cancel(); self.listener = nil; self.beat?.cancel(); self.beat = nil
            self.clients.values.forEach { $0.c.cancel() }; self.clients = [:]; self.frame = nil
        }
    }
    func push(_ s: Slide) {
        guard let j = try? Self.encoder.encode(s) else { return }
        q.async {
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

    private func accept(_ c: NWConnection) {
        c.stateUpdateHandler = { [weak self] s in
            switch s { case .failed, .cancelled: self?.drop(c); default: break }
        }
        c.start(queue: q); read(c, Data())
    }
    private func drop(_ c: NWConnection) {
        if clients.removeValue(forKey: ObjectIdentifier(c)) != nil { count() }
    }
    private func count() { let n = clients.values.filter { !$0.screen }.count; DispatchQueue.main.async { self.onViewers?(n) } }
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
        guard arg("k") == token else {
            return reply(c, "403 Forbidden", "text/html; charset=utf-8", Data("<meta charset=utf-8><meta name=viewport content='width=device-width'><body style='font:18px sans-serif;padding:40px'>맥의 BAEKCo에서 QR을 다시 찍어 주세요.".utf8))
        }
        func file(_ n: String, _ e: String, _ type: String) {
            guard let p = Bundle.main.url(forResource: n, withExtension: e), let d = try? Data(contentsOf: p) else { return reply(c, "404 Not Found", "text/plain", Data()) }
            reply(c, "200 OK", type, d)
        }
        switch (String(first[0]), u.path) {
        case ("GET", "/"): file("presenter", "html", "text/html; charset=utf-8")
        case ("GET", "/tiger.png"): file("tiger", "png", "image/png")
        case ("GET", "/awake.mp4"): file("awake", "mp4", "video/mp4")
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
