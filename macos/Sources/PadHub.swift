// 폰 여러 대를 조이스틱으로: 폰(앱·웹) → BAEKCo → BAEKGAME
// BAEKGAME 이 켜지면 pad.json 에 포트와 열쇠를 적어 둔다. 한 줄 JSON 을 주고받는다(규격 v1).
import SwiftUI
import Network

struct PadInfo: Identifiable, Equatable {
    let id: String
    var name: String, web: Bool, seat: Int?, color: String, bits: UInt32, away: Bool
}

final class PadHub: ObservableObject {
    static let shared = PadHub()
    @Published private(set) var pads: [PadInfo] = []
    @Published private(set) var linked = false            // BAEKGAME 과 이어짐
    @Published private(set) var title = ""                // 지금 하는 게임
    static let limit = 12
    static let file = HOME.appendingPathComponent("Library/Application Support/BAEKCODE/pad.json")

    private final class Pad {
        let id: String; var name: String, web: Bool, owner: ObjectIdentifier, send: (Data) -> Void
        var bits: UInt32 = 0, seen = CFAbsoluteTimeGetCurrent(), seat: Int?, color = "", nick = "", gone: Double?
        init(_ id: String, _ name: String, _ web: Bool, _ o: ObjectIdentifier, _ s: @escaping (Data) -> Void) { self.id = id; self.name = name; self.web = web; owner = o; send = s }
    }
    private var q: DispatchQueue!                         // 서버 큐. 아래 상태는 모두 여기서만 만진다
    private var all: [String: Pad] = [:], order: [String] = []
    private var game: NWConnection?, ready = false, buf = Data(), gameLine: Data?, gameTitle = ""
    private var poll: DispatchSourceTimer?, beat: DispatchSourceTimer?, dirty = false, running = false
    /// BAEKGAME 이 켜지거나 꺼짐 (메인 스레드)
    var onGame: ((Bool) -> Void)?

    func start(_ queue: DispatchQueue) {
        q = queue
        q.async {
            let t = DispatchSource.makeTimerSource(queue: self.q); t.schedule(deadline: .now() + 0.5, repeating: 1.5); t.setEventHandler { [weak self] in self?.look() }; t.resume(); self.poll = t
        }
    }

    // MARK: 폰 (서버 큐에서 부른다)
    func join(_ id: String, _ name: String, web: Bool, owner: ObjectIdentifier, send: @escaping (Data) -> Void) -> Bool {
        guard id.range(of: "^[A-Za-z0-9-]{4,48}$", options: .regularExpression) != nil else { return false }
        let clean = String(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.map(Character.init)).trimmingCharacters(in: .whitespaces)
        let n = clean.isEmpty ? "폰" : String(clean.prefix(20))
        if let p = all[id] {                              // 잠깐 끊겼다 돌아옴: 자리를 그대로
            let renamed = p.name != n
            p.owner = owner; p.send = send; p.web = web; p.name = n; p.gone = nil; p.seen = CFAbsoluteTimeGetCurrent()
            if renamed { tell(["t": "join", "id": id, "name": n]) }
            set(p, 0)
        } else {
            guard all.count < Self.limit else { return false }
            let p = Pad(id, n, web, owner, send); all[id] = p; order.append(id)
            tell(["t": "join", "id": id, "name": n])
            dlog("pad join \(web ? "web" : "app") \(all.count)")
        }
        let p = all[id]!
        send(json(["t": "link", "game": ready])); if let g = gameLine { send(g) }
        if ready, let s = p.seat { send(json(["t": "seat", "seat": s, "color": p.color, "name": p.nick])) }
        ticking(); publish(); return true
    }
    func state(_ id: String, _ bits: UInt32, owner: ObjectIdentifier) {
        guard let p = all[id], p.owner == owner else { return }
        p.seen = CFAbsoluteTimeGetCurrent(); set(p, bits & 0x3FFF)
    }
    /// 연결이 끊김. 버튼은 바로 떼고, 4초 안에 돌아오면 자리를 지켜 준다
    func lost(_ owner: ObjectIdentifier) { for p in all.values where p.owner == owner && p.gone == nil { set(p, 0); p.gone = CFAbsoluteTimeGetCurrent(); publish() } }
    func leave(_ id: String, owner: ObjectIdentifier) { if all[id]?.owner == owner { remove(id) } }
    func removeAll(webOnly: Bool = false) { for p in all.values where !webOnly || p.web { remove(p.id) } }

    private func remove(_ id: String) {
        guard all.removeValue(forKey: id) != nil else { return }
        order.removeAll { $0 == id }; tell(["t": "leave", "id": id]); dlog("pad leave \(all.count)"); ticking(); publish()
    }
    private func set(_ p: Pad, _ b: UInt32) {
        guard p.bits != b else { return }
        p.bits = b; tell(["t": "pad", "id": p.id, "b": b]); publish()
    }
    private func ticking() {
        if all.isEmpty { beat?.cancel(); beat = nil; return }
        guard beat == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: q); t.schedule(deadline: .now() + 0.25, repeating: 0.25, leeway: .milliseconds(20))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            let now = CFAbsoluteTimeGetCurrent()
            for p in Array(self.all.values) {
                if let g = p.gone, now - g > 4 { self.remove(p.id); continue }
                if p.bits != 0 && now - p.seen > 0.9 { self.set(p, 0) }        // 누른 채로 소식이 끊김
                else if p.bits != 0 { self.tell(["t": "pad", "id": p.id, "b": p.bits]) }
            }
        }
        t.resume(); beat = t
    }

    // MARK: 진짜 조이스틱 — 등록한 이름과 켜짐을 BAEKGAME 에 알려 준다(선택 규격)
    private var stickLine: [String: Any]?
    func sticks(_ l: [Stick]) {
        let o: [String: Any] = ["t": "sticks", "list": l.filter(\.on).map { ["id": $0.id, "name": $0.name, "active": $0.active] as [String: Any] }]
        q?.async { self.stickLine = o; self.tell(o) }
    }
    // MARK: 키보드 — 어느 쪽을 누가 쓰는지만. 빈 목록이면 게임이 알아서
    private var keyLine: [String: Any]?
    func keyboards(_ l: [[String: String]]) { let o: [String: Any] = ["t": "keyboards", "list": l]; q?.async { self.keyLine = o; self.tell(o) } }
    // MARK: 게임 화면 — 몇 P 화면이 게임 그림의 어디인지(0…1). 없으면 전체
    struct View { var aspect: CGFloat?, rects: [Int: CGRect] = [:], seats: [String: Int] = [:] }
    private var view = View()
    func views(_ done: @escaping (View) -> Void) {
        q?.async { var v = self.view; for p in self.all.values { if let s = p.seat, s > 0 { v.seats[p.id] = s } }; DispatchQueue.main.async { done(v) } }
    }
    private func took(view o: [String: Any]) {
        var v = View(); if let a = o["aspect"] as? Double, a > 0.3, a < 6 { v.aspect = a }
        for r in o["list"] as? [[String: Any]] ?? [] {
            guard let n = r["seat"] as? Int, (1...8).contains(n), let x = r["x"] as? Double, let y = r["y"] as? Double, let w = r["w"] as? Double, let h = r["h"] as? Double,
                  x >= 0, y >= 0, w > 0.05, h > 0.05, x + w <= 1.001, y + h <= 1.001 else { continue }
            v.rects[n] = CGRect(x: x, y: y, width: w, height: h)
        }
        view = v; GameCast.shared.refresh()
    }
    // MARK: BAEKGAME
    private func look() {
        struct F: Decodable { var v: Int, port: UInt16, token: String, pid: Int32 }
        let f = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(F.self, from: $0) }
        let on = f.map { $0.v == 1 && $0.port > 0 && $0.pid > 0 && (kill($0.pid, 0) == 0 || errno == EPERM) } ?? false
        if on != running { running = on; DispatchQueue.main.async { self.onGame?(on) } }
        guard on, let f, game == nil else { return }
        let o = NWProtocolTCP.Options(); o.noDelay = true; o.connectionTimeout = 2
        let c = NWConnection(host: "127.0.0.1", port: .init(rawValue: f.port)!, using: NWParameters(tls: nil, tcp: o)); game = c; buf = Data()
        c.stateUpdateHandler = { [weak self] s in
            guard let self, self.game === c else { return }
            switch s {
            case .ready:
                let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
                self.write(["t": "hello", "v": 1, "token": f.token, "app": "BAEKCo \(v)"]); self.receive(c)
            case .failed, .cancelled, .waiting: self.close()
            default: break
            }
        }
        c.start(queue: q)
    }
    private func close() {
        let c = game; game = nil; c?.cancel(); buf = Data()
        guard ready else { return }
        ready = false; gameLine = nil; gameTitle = ""; view = View(); dlog("game link closed")
        for p in all.values { p.seat = nil; p.color = ""; p.nick = "" }
        cast(["t": "link", "game": false]); publish(); DispatchQueue.main.async { Sticks.shared.clearSeats(); Keyboards.shared.clearSeats() }
    }
    private func receive(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] d, _, end, err in
            guard let self, self.game === c else { return }
            if let d { self.buf.append(d) }
            while let i = self.buf.firstIndex(of: 10) {
                let line = Data(self.buf[self.buf.startIndex..<i]); self.buf = Data(self.buf[(i + 1)...])
                if let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] { self.got(o) }
            }
            if end || err != nil || self.buf.count > 65536 { self.close() } else { self.receive(c) }
        }
    }
    private func got(_ o: [String: Any]) {
        switch o["t"] as? String {
        case "welcome":
            ready = true; dlog("game link ready"); cast(["t": "link", "game": true])
            for id in order { if let p = all[id] { tell(["t": "join", "id": id, "name": p.name]); if p.bits != 0 { tell(["t": "pad", "id": id, "b": p.bits]) } } }
            if let s = stickLine { tell(s) }
            if let k = keyLine { tell(k) }
            publish()
        case "seat":
            guard let id = o["id"] as? String, let s = o["seat"] as? Int, (0...8).contains(s) else { return }
            let r = o["color"] as? String ?? "", c = r.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil ? r : "#FFFFFF"
            // 게임 속 이름표(예: Bravo)
            let nick = String(String((o["name"] as? String ?? "").unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.map(Character.init)).trimmingCharacters(in: .whitespaces).prefix(20))
            guard let p = all[id] else { if id.hasPrefix("hid-") { DispatchQueue.main.async { Sticks.shared.seat(id, s, c) } } else if id == "K1" || id == "K2" { DispatchQueue.main.async { Keyboards.shared.seat(id, s, c, nick) } }; return }
            p.seat = s; p.color = c; p.nick = nick
            p.send(json(["t": "seat", "seat": s, "color": p.color, "name": nick])); publish(); GameCast.shared.refresh()
        case "game":
            let t = String((o["title"] as? String ?? "").prefix(40))
            var keys: [String: String] = [:]
            for (k, v) in o["keys"] as? [String: Any] ?? [:] { if let n = Int(k), (0..<14).contains(n), let s = v as? String { keys[k] = String(s.prefix(10)) } }
            gameTitle = t; let l = json(["t": "game", "title": t, "keys": keys]); gameLine = l
            for p in all.values where p.gone == nil { p.send(l) }
            publish()
        case "view": took(view: o)
        case "rumble":
            guard let id = o["id"] as? String, let p = all[id], p.gone == nil, let ms = o["ms"] as? Double, let w = o["power"] as? Double, ms > 0, w > 0 else { return }
            p.send(json(["t": "rumble", "ms": Int(min(ms, 2000)), "power": min(w, 1)]))
        default: break
        }
    }
    private func tell(_ o: [String: Any]) { if ready { write(o) } }
    private func write(_ o: [String: Any]) { game?.send(content: json(o) + [10], completion: .contentProcessed { _ in }) }
    private func cast(_ o: [String: Any]) { let d = json(o); for p in all.values where p.gone == nil { p.send(d) } }
    private func json(_ o: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data() }

    /// 화면은 1초에 15번까지만 새로 그린다
    private func publish() {
        guard !dirty else { return }
        dirty = true
        q.asyncAfter(deadline: .now() + 0.066) {
            self.dirty = false
            let l = self.order.compactMap { self.all[$0] }.map { PadInfo(id: $0.id, name: $0.name, web: $0.web, seat: $0.seat, color: $0.color, bits: $0.bits, away: $0.gone != nil) }
            let r = self.ready, t = self.gameTitle
            DispatchQueue.main.async { if self.pads != l { self.pads = l }; if self.linked != r { self.linked = r }; if self.title != t { self.title = t } }
        }
    }
}
