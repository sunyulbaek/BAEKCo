// 폰 → 맥 사진 가져오기 (photos.sh 를 기기마다 실행)
import SwiftUI

final class Photos: ObservableObject {
    static let shared = Photos()
    @Published var auto = UserDefaults.standard.object(forKey: "autoImport") as? Bool ?? true {
        didSet { UserDefaults.standard.set(auto, forKey: "autoImport"); if auto { ready = [] } }
    }
    @Published private(set) var working = false
    @Published private(set) var result = ""
    @Published private(set) var recent: [URL] = []
    let folder = HOME.appendingPathComponent("Pictures/BAEKCO Galaxy")
    private var ready: Set<String> = [], busy = false, timer: Timer?
    private let q = DispatchQueue(label: "photos")

    func start() {
        reload()
        timer = .scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.tick() }
    }
    private func tick() {
        let d = DeviceManager.shared.devices.filter { $0.online && $0.guest == nil }      // 손님 폰은 절대 자동으로 가져오지 않는다
        ready.formIntersection(d.map(\.id))
        guard auto, !busy, !d.isEmpty else { return }
        busy = true; let first = d.filter { !ready.contains($0.id) }.map(\.id); ready.formUnion(first)
        q.async {
            var n = 0
            for x in d { n += self.run(x, first.contains(x.id) ? ["reset"] : ["new"]) }
            DispatchQueue.main.async { self.busy = false; if n > 0 { self.done(n); self.notify() } }
        }
    }
    private func run(_ d: Device, _ args: [String]) -> Int {
        guard let t = d.transport, let s = Bundle.main.path(forResource: "photos", ofType: "sh") else { return 0 }
        let o = Shell.run("/bin/bash", [s] + args, timeout: 600, extra: ["BAEKCO_SERIAL": t, "BAEKCO_ID": d.id, "BAEKCO_GUEST": d.guest == nil ? "" : "1"]).out
        return o.split(separator: "\n").first.flatMap { Int($0) } ?? 0
    }
    func bring(_ args: [String], only: Device? = nil) {
        let d = only.map { [$0] } ?? DeviceManager.shared.devices.filter { $0.online && $0.guest == nil }
        guard !d.isEmpty else { result = L("연결된 내 기기가 없어요. 먼저 기기를 연결해 주세요.", "None of your devices is connected."); return }
        working = true; result = ""
        q.async {
            let n = d.reduce(0) { $0 + self.run($1, args) }
            DispatchQueue.main.async { self.working = false; if n == 0 { self.result = L("새로 가져올 사진이 없어요", "No new photos") } else { self.done(n) } }
        }
    }
    /// 맥의 파일을 폰의 Download 폴더로
    func send(to d: Device) {
        guard let t = d.transport else { return }
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false; p.prompt = L("보내기", "Send")
        guard p.runModal() == .OK, !p.urls.isEmpty else { return }
        working = true; result = ""; let u = p.urls
        q.async {
            let n = u.filter { Shell.run("adb", ["-s", t, "push", $0.path, "/sdcard/Download/"], timeout: 1800).ok }.count
            Shell.run("adb", ["-s", t, "shell", "content call --uri content://media --method scan_volume --arg external_primary"], timeout: 20)
            DispatchQueue.main.async { self.working = false; self.result = n == u.count ? L("\(n)개를 폰의 Download 폴더로 보냈어요", "Sent \(n) to the phone’s Download folder") : L("\(u.count)개 중 \(n)개만 보냈어요. 연결을 확인하고 다시 보내 주세요.", "Sent \(n) of \(u.count). Check the connection and try again.") }
        }
    }
    private func done(_ n: Int) {
        result = n == 1 ? L("1장을 가져왔어요. ⌘V로 바로 붙여 넣을 수 있어요", "Got 1 photo. Press ⌘V to paste it") : L("\(n)장을 가져왔어요", "Got \(n) photos"); reload()
    }
    private func notify() {
        Shell.make("/usr/bin/osascript", ["-e", "display notification \"\(result)\" with title \"\(APP)\""]).map { try? $0.run() }
    }
    func reload() {
        DispatchQueue.global().async {
            let fm = FileManager.default, ext: Set<String> = ["jpg", "jpeg", "png", "heic", "webp", "gif"]
            let days = ((try? fm.contentsOfDirectory(at: self.folder, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent > $1.lastPathComponent }.prefix(4)
            var f: [(URL, Date)] = []
            for d in days { for u in (try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] where ext.contains(u.pathExtension.lowercased()) {
                f.append((u, (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)) } }
            let r = f.sorted { $0.1 > $1.1 }.prefix(12).map(\.0)
            DispatchQueue.main.async { self.recent = r }
        }
    }
    func openFolder() { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); NSWorkspace.shared.open(folder) }
}
