// 손님 기기: 몇 번만 연결하고, 화면·파일은 그 폰에서 [허용]을 눌러야 열린다
// QR 페어링: 폰의 '무선 디버깅 → QR 코드로 기기 페어링'으로 케이블 없이 바로 등록
import SwiftUI

enum Role: Int { case mine = 0, once = 1, five = 5 }
struct GuestPass: Codable, Equatable {
    var left: Int            // 앞으로 더 연결할 수 있는 횟수
    var ask = false          // 아직 내 기기인지 손님인지 고르지 않음
    var label: String { ask ? L("새 기기", "New") : left == 0 ? L("손님 · 이번만", "Guest · This time") : L("손님 · \(left)번 남음", "Guest · \(left) left") }
}
enum Grant: String { case screen, files }

final class Consent: ObservableObject {
    static let shared = Consent()
    enum Answer { case yes, no, stop }
    @Published private(set) var waiting: Set<String> = []      // "기기|종류"
    @Published private(set) var refused: Set<String> = []
    private struct Ask { let device: String, kind: Grant, name: String; var state = "ask"; var done: (() -> Void)? }
    private var asks: [String: Ask] = [:], granted: Set<String> = []       // 메인 스레드 전용
    private let lock = NSLock(); private var pages: [String: Data] = [:]   // 서버 큐에서 읽는다

    func has(_ d: String, _ k: Grant) -> Bool { granted.contains("\(d)|\(k.rawValue)") }
    /// 폰에 허용 화면을 띄우고, 허용하면 이어서 한다
    func need(_ k: Grant, _ d: Device, then: @escaping () -> Void) {
        guard d.guest != nil, !has(d.id, k) else { return then() }
        let key = "\(d.id)|\(k.rawValue)"; refused.remove(key); waiting.insert(key)
        for (n, a) in asks where a.device == d.id && a.kind == k { asks[n] = nil; page(n) }
        let n = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        asks[n] = Ask(device: d.id, kind: k, name: d.name, done: then); page(n)
        Presenter.shared.openAsk(on: d, n) { ok in if !ok { self.asks[n] = nil; self.waiting.remove(key); self.refused.insert(key) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { if self.asks[n]?.state == "ask" { self.asks[n]?.state = "late"; self.page(n); self.waiting.remove(key) } }
    }
    /// 폰의 답 (서버 → 메인)
    func answer(_ n: String, _ a: Answer) {
        guard var x = asks[n] else { return }
        let key = "\(x.device)|\(x.kind.rawValue)"
        switch a {
        case .yes where x.state == "ask":
            x.state = "yes"; let f = x.done; x.done = nil; asks[n] = x; granted.insert(key); waiting.remove(key); f?()
        case .no where x.state == "ask": x.state = "no"; asks[n] = x; waiting.remove(key); refused.insert(key)
        case .stop where x.state == "yes":
            x.state = "stop"; asks[n] = x; granted.remove(key); if x.kind == .screen { DeviceManager.shared.stopMirror(x.device) }
        default: break
        }
        dlog("consent \(x.kind.rawValue) \(asks[n]?.state ?? "")"); page(n)
    }
    /// 연결이 끊기면 허용도 끝난다
    func end(_ d: String) {
        let p = d + "|"; granted = granted.filter { !$0.hasPrefix(p) }; waiting = waiting.filter { !$0.hasPrefix(p) }; refused = refused.filter { !$0.hasPrefix(p) }
        for (n, a) in asks where a.device == d { asks[n] = nil; page(n) }
    }
    private func page(_ n: String) {
        let d = asks[n].flatMap { try? JSONSerialization.data(withJSONObject: ["kind": $0.kind.rawValue, "state": $0.state, "mac": MAC_NAME]) }
        lock.lock(); pages[n] = d; lock.unlock()
    }
    func info(_ n: String) -> Data? { lock.lock(); defer { lock.unlock() }; return pages[n] }
}

/// QR 한 번으로 연결. adb 가 폰이 알리는 이름을 보고 찾는다
final class QRPair: ObservableObject {
    enum Step: Equatable { case waiting, pairing, joining, done(String), failed }
    @Published private(set) var step = Step.waiting
    @Published private(set) var code = ""
    private var run = 0
    private let q = DispatchQueue(label: "qrpair")
    private static func word(_ n: Int) -> String { let c = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789"); var g = SystemRandomNumberGenerator(); return String((0..<n).map { _ in c.randomElement(using: &g)! }) }

    func start(_ role: @escaping () -> Role) {
        run += 1; let me = run, name = "baekco-" + Self.word(8), pass = Self.word(10)
        step = .waiting; code = "WIFI:T:ADB;S:\(name);P:\(pass);;"
        let dm = DeviceManager.shared
        q.async {
            func alive() -> Bool { DispatchQueue.main.sync { self.run == me } }
            func say(_ s: Step) { DispatchQueue.main.async { if self.run == me { self.step = s } } }
            func services() -> [[String]] { Shell.run("adb", ["mdns", "services"], timeout: 4).out.split(separator: "\n").map { $0.split(whereSeparator: { $0 == "\t" || $0 == " " }).map(String.init) }.filter { $0.count >= 3 } }
            while alive() {
                guard let s = services().first(where: { $0[0] == name && $0[1].contains("_adb-tls-pairing") }) else { usleep(600_000); continue }
                say(.pairing)
                let o = Shell.run("adb", ["pair", s[2], pass], timeout: 20).out
                guard o.contains("Successfully"), let r = o.range(of: "guid=[A-Za-z0-9_.-]+", options: .regularExpression) else { dlog("qr pair failed"); say(.failed); return }
                let guid = String(o[r].dropFirst(5)); say(.joining); dm.expect(guid)
                for _ in 0..<20 {
                    if let c = services().first(where: { $0[0].hasPrefix(guid) && $0[1].contains("_adb-tls-connect") }) { dm.expect(c[2]); Shell.run("adb", ["connect", c[2]], timeout: 6) }
                    let up = Shell.run("adb", ["devices"], timeout: 4).out.split(separator: "\n").map { $0.split(whereSeparator: { $0 == "\t" || $0 == " " }).map(String.init) }
                        .first { $0.count > 1 && $0[1] == "device" && ($0[0].hasPrefix(guid) || dm.expected($0[0]) && $0[0].contains(":")) }
                    if let t = up?[0] {
                        let serial = Shell.run("adb", ["-s", t, "shell", "getprop ro.serialno"], timeout: 5).out.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !serial.isEmpty { DispatchQueue.main.async { guard self.run == me else { return }; dm.register(serial, role()); self.step = .done(serial) }; dlog("qr pair ok"); return }
                    }
                    usleep(500_000)
                }
                say(.failed); return
            }
        }
    }
    func stop() { run += 1 }
}
