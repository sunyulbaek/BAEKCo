// 폰 앱과의 연결. 한 줄(TCP)로 대본·화면 영상·펜 입력을 모두 주고받는다.
// 묶음 = 길이(4) + 종류(1) + 내용.  맥→폰: J 대본, I 정보, F 영상 설정, V 영상, P 응답시간
//                                  폰→맥: C 명령, W 화면 보기, A 받음, E 입력, P 응답시간, N·G·X 조이스틱 들어옴·버튼·나감 (맥→폰은 K), Y 게임 화면 보기,
//                                  T 트랙패드로 볼 모니터, M 트랙패드 움직임 (맥→폰은 U 커서 자리)
import Foundation
import Network
import CoreMedia

final class AppLink {
    final class Client {
        let c: NWConnection; var needKey = true, buf = Data(), sent: [UInt32: Double] = [:], pad: String?, game = false, track = false
        fileprivate(set) weak var pipe: VideoPipe?
        init(_ c: NWConnection) { self.c = c }
        func send(_ t: Character, _ d: Data) {
            var n = UInt32(d.count + 1).bigEndian
            c.send(content: Data(bytes: &n, count: 4) + [t.asciiValue!] + d, completion: .contentProcessed { _ in })
        }
        func watch(_ p: VideoPipe?) { guard pipe !== p else { return }; pipe?.leave(self); pipe = p; needKey = true; sent = [:]; p?.enter(self) }
    }
    private let q: DispatchQueue
    private var clients: [ObjectIdentifier: Client] = [:]
    private var slide = Data(), info = Data()
    var onCount: (() -> Void)?, onCommand: ((String) -> Void)?, onInput: ((ObjectIdentifier, Data) -> Void)?, onTrack: ((ObjectIdentifier, UInt32, Bool) -> Void)?, onMove: ((ObjectIdentifier, Data) -> Void)?, onType: ((ObjectIdentifier, [String: Any]) -> Void)?, onPad: (() -> Void)?, onServers: ((ObjectIdentifier, [String: Any]?) -> Void)?
    private let display: VideoPipe                           // 보조 모니터
    init(_ q: DispatchQueue) { self.q = q; display = VideoPipe(q) }

    // 아래는 모두 서버 큐(q)에서 부른다
    var count: Int { clients.count }
    var wantsVideo: Bool { !display.isEmpty }
    func push(frame px: CVPixelBuffer?) { display.push(px) }
    func client(_ id: ObjectIdentifier) -> Client? { clients[id] }
    var pads: [ObjectIdentifier: String?] { clients.mapValues(\.pad) }
    func attach(_ c: NWConnection) {
        let k = Client(c); clients[ObjectIdentifier(c)] = k; onCount?()
        c.send(content: Data("HTTP/1.1 101 Switching Protocols\r\nUpgrade: baekco\r\nConnection: Upgrade\r\n\r\n".utf8), completion: .contentProcessed { _ in })
        send(k, "I", info); send(k, "J", slide); read(k)
    }
    func drop(_ c: NWConnection) -> Bool { let i = ObjectIdentifier(c); PadHub.shared.lost(i); clients[i]?.watch(nil); GameCast.shared.want(i, false); onTrack?(i, 0, false); onServers?(i, nil); return clients.removeValue(forKey: i) != nil }
    func closeAll() { clients.values.forEach { let i = ObjectIdentifier($0.c); PadHub.shared.lost(i); $0.watch(nil); GameCast.shared.want(i, false); onTrack?(i, 0, false); $0.c.cancel() }; clients = [:] }
    func push(slide d: Data) { slide = d; clients.values.forEach { send($0, "J", d) } }
    func push(info d: Data) { guard d != info else { return }; info = d; clients.values.forEach { send($0, "I", d) } }

    private func send(_ k: Client, _ t: Character, _ d: Data) { k.send(t, d) }
    private func read(_ k: Client) {
        k.c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] d, _, end, err in
            guard let self else { return }
            if let d { k.buf.append(d) }
            while k.buf.count >= 5 {
                let b = k.buf, n = Int(b.u32(0))
                guard n >= 1, n < 1 << 20 else { k.c.cancel(); return }
                guard b.count >= 4 + n else { break }
                let s = b.startIndex
                self.got(k, b[s + 4], Data(b[(s + 5)..<(s + 4 + n)])); k.buf = Data(b[(s + 4 + n)...])
            }
            if end || err != nil { k.c.cancel() } else { self.read(k) }
        }
    }
    private func got(_ k: Client, _ t: UInt8, _ d: Data) {
        switch Character(UnicodeScalar(t)) {
        case "C": let s = String(decoding: d, as: UTF8.self); DispatchQueue.main.async { self.onCommand?(s) }
        case "W": if d.first == 1 { if k.pipe === display { k.needKey = true; k.sent = [:]; display.wake() } else { k.watch(display) } } else if k.pipe === display { k.watch(nil) }
        case "Y":
            let on = d.first == 1; k.game = on; if on { k.needKey = true; k.sent = [:]; k.pipe?.wake() } else if k.pipe !== display { k.watch(nil) }
            GameCast.shared.want(ObjectIdentifier(k.c), on)
        case "T" where d.count == 5:
            let n = d.u32(0), see = d.last == 1; k.track = n != 0
            if k.track && see { k.needKey = true; k.sent = [:]; k.pipe?.wake() } else if k.pipe !== display { k.watch(nil) }
            onTrack?(ObjectIdentifier(k.c), n, see)
        case "R": if let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { onServers?(ObjectIdentifier(k.c), o) }      // 폰에서 서버 쓰기
        case "B": if k.track, let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { onType?(ObjectIdentifier(k.c), o) }      // 폰 키보드
        case "M": if k.track { onMove?(ObjectIdentifier(k.c), d) }
        case "A" where d.count == 4: k.pipe?.got(k, d.u32(0))
        case "P": send(k, "P", d)
        case "E": onInput?(ObjectIdentifier(k.c), d)
        case "N":                                   // 조이스틱으로 들어옴
            guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let id = o["id"] as? String else { break }
            if PadHub.shared.join(id, o["name"] as? String ?? "", web: false, owner: ObjectIdentifier(k.c), send: { [weak self, weak k] in if let k { self?.send(k, "K", $0) } }) { k.pad = id; onPad?(); if k.game { GameCast.shared.refresh() } }
        case "G" where d.count == 4: if let id = k.pad { PadHub.shared.state(id, d.u32(0), owner: ObjectIdentifier(k.c)) }
        case "X": if let id = k.pad { PadHub.shared.leave(id, owner: ObjectIdentifier(k.c)); k.pad = nil }
        default: break
        }
    }
}

/// 영상 한 줄기: 장면을 받아 압축해서 보는 폰들에게 보낸다.
/// 폰이 '받았다'고 답한 만큼만 보내서 느린 망에서도 밀리지 않게 한다. 서버 큐(q)에서만 부른다
final class VideoPipe {
    private let q: DispatchQueue, ahead: Int, late: Double, top: Int, calm: Double
    private var members: [ObjectIdentifier: AppLink.Client] = [:]
    private var encoder: Encoder?, pending: CVPixelBuffer?, latest: CVPixelBuffer?, encoding = 0, seq: UInt32 = 0
    private var slow = 0.0, tuned = 0.0
    /// game: 밀리느니 장면을 건너뛴다. sharp: 글자가 읽히게 더 또렷하게
    init(_ q: DispatchQueue, game: Bool = false, sharp: Bool = false) { self.q = q; ahead = game ? 4 : 10; late = game ? 0.12 : 0.3; top = game && !sharp ? 6_000_000 : 12_000_000; calm = game ? 0.05 : 0.12 }
    var isEmpty: Bool { members.isEmpty }
    fileprivate func enter(_ k: AppLink.Client) { members[ObjectIdentifier(k)] = k; wake() }
    fileprivate func leave(_ k: AppLink.Client) { members[ObjectIdentifier(k)] = nil; if members.isEmpty { stop() } }
    fileprivate func wake() { repeats = 6; pending = pending ?? latest; pump() }
    fileprivate func got(_ k: AppLink.Client, _ n: UInt32) {
        if let at = k.sent[n] { slow = slow * 0.9 + (CFAbsoluteTimeGetCurrent() - at) * 0.1 }
        k.sent = k.sent.filter { $0.key > n }; tune(); pump()
    }
    func push(_ px: CVPixelBuffer?) {
        latest = px
        guard let px else { stop(); return }
        if !members.isEmpty { pending = px; repeats = 6; fresh = CFAbsoluteTimeGetCurrent(); pump() }
    }
    // 화면이 멈추면 같은 장면을 몇 번 더 보낸다: 폰 디코더가 쥐고 있던 마지막 장면까지 나오고 화질도 또렷해진다
    private var repeats = 0, waiting = false, fresh = 0.0
    private func again() {
        guard repeats > 0, !waiting else { return }
        waiting = true
        q.asyncAfter(deadline: .now() + 0.035) { [weak self] in
            guard let self else { return }
            self.waiting = false
            guard self.repeats > 0, !self.members.isEmpty else { return }
            if self.pending == nil, CFAbsoluteTimeGetCurrent() - self.fresh > 0.03, let l = self.latest { self.repeats -= 1; self.pending = l; self.pump() }
            self.again()
        }
    }
    private func stop() { encoder = nil; pending = nil; encoding = 0; for k in members.values { k.sent = [:]; k.needKey = true } }
    private func pump() {
        guard let px = pending, encoding < 2 else { return }
        let now = CFAbsoluteTimeGetCurrent(), v = Array(members.values)
        // 느린 폰 하나 때문에 다른 폰까지 멈추지 않게, 받을 수 있는 폰이 하나라도 있으면 보낸다
        let able = v.filter { $0.sent.count < ahead && now - ($0.sent.values.min() ?? now) < late }
        guard !able.isEmpty else { return }
        pending = nil
        let w = CVPixelBufferGetWidth(px), h = CVPixelBufferGetHeight(px)
        if encoder == nil || encoder!.w != w || encoder!.h != h {
            let e = Encoder(w, h); encoder = e; if top < 12_000_000 { e?.bitrate = 4_000_000 }; v.forEach { $0.needKey = true }; encoding = 0
            e?.onFrame = { [weak self, weak e] cfg, data, key in self?.q.async { if let e, self?.encoder === e { self?.deliver(cfg, data, key) } } }
        }
        let key = able.contains { $0.needKey }
        guard let e = encoder, e.encode(px, key: key) else { encoder = nil; return }
        encoding += 1; again()
    }
    private func deliver(_ cfg: Data?, _ data: Data?, _ key: Bool) {
        encoding = max(0, encoding - 1)
        if let data {
            seq &+= 1; var n = seq.bigEndian; let head = Data(bytes: &n, count: 4), now = CFAbsoluteTimeGetCurrent()
            for k in members.values where key || !k.needKey {
                if k.sent.count > ahead * 2 { k.needKey = true; continue }     // 너무 밀린 폰은 쉬었다가 새 장면부터
                if key { k.needKey = false; if let cfg { k.send("F", cfg) } }
                k.sent[seq] = now; k.send("V", head + data)
            }
        }
        pump()
    }
    private func tune() {
        let now = CFAbsoluteTimeGetCurrent(); guard now - tuned > 1, let e = encoder else { return }
        tuned = now
        if slow > calm * 1.8 { e.bitrate = max(1_000_000, e.bitrate * 7 / 10) } else if slow < calm { e.bitrate = min(top, e.bitrate * 11 / 10) }
    }
}
extension Data {
    func u32(_ o: Int) -> UInt32 { let s = startIndex + o; return self[s..<(s + 4)].reduce(0) { $0 << 8 | UInt32($1) } }
    func f32(_ o: Int) -> Double { Double(Float(bitPattern: u32(o))) }
}
