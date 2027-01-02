// 같은 BAEKCODE(구글) 계정이면 서버 목록과 별명이 모든 기기에 따라온다.
// 올리는 것: 이름, 주소, 사용자, 포트, 서버의 공개 신원, 기기의 공개 열쇠. 암호와 비밀 열쇠는 올리지 않는다.
// 계정만으로는 서버에 들어갈 수 없다: 새 기기의 열쇠는 이미 쓰던 맥에서 [허용]을 눌러야 서버에 등록된다.
import Foundation

final class Cloud: ObservableObject {
    static let shared = Cloud()
    struct Row: Codable, Equatable { var id: String, name: String, host: String, username: String, port: Int, host_keys: [String], gui: Bool, deleted: Bool, at: Int64 }
    struct Dev: Codable, Equatable, Identifiable { var id: String, name: String, pubkey: String, at: Int64 }
    enum State: Equatable { case off, syncing, ok(Date), failed }
    @Published private(set) var state = State.off
    @Published private(set) var waiting: [Dev] = []            // 허용을 기다리는 새 기기
    private var timer: Timer?, running = false, again = false, soon: DispatchWorkItem?
    static var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    func start() { timer?.invalidate(); timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.sync() }; sync() }
    /// 바꾼 직후: 잇따른 변경은 한 번으로 모은다
    func touch() { soon?.cancel(); let w = DispatchWorkItem { [weak self] in self?.sync() }; soon = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w) }
    func sync() {
        guard Account.shared.me != nil else { state = .off; waiting = []; return }
        guard !running else { again = true; return }
        running = true; if case .ok = state {} else { state = .syncing }
        Task { @MainActor in
            do {
                let d = try await Account.shared.rest("GET", "baekco_servers?select=id,name,host,username,port,host_keys,gui,deleted,at"), rows = try JSONDecoder().decode([Row].self, from: d)
                let up = Servers.shared.merge(rows)
                if !up.isEmpty { _ = try await Account.shared.rest("POST", "baekco_servers?on_conflict=user_id,id", try JSONEncoder().encode(up)) }
                let v = try await Account.shared.rest("GET", "baekco_devices?select=id,name,pubkey,at"), devs = try JSONDecoder().decode([Dev].self, from: v)
                let known = Set(Servers.shared.phones.map(\.key)), no = Set(UserDefaults.standard.stringArray(forKey: "refusedKeys") ?? [])
                let w = devs.filter { Servers.valid($0.pubkey) && !known.contains($0.pubkey) && !no.contains($0.pubkey) }; if w != waiting { waiting = w }
                state = .ok(Date())
            } catch { if state != .failed { dlog("sync: \(error)") }; state = .failed }
            running = false; if again { again = false; touch() }
        }
    }
    func refuse(_ d: Dev) { UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: "refusedKeys") ?? []) + [d.pubkey], forKey: "refusedKeys"); waiting.removeAll { $0.id == d.id } }
    func allow(_ d: Dev) { waiting.removeAll { $0.id == d.id }; Servers.shared.approve(d.pubkey, d.name) { } }
}
