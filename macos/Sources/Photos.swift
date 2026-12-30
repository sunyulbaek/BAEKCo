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
        let d = DeviceManager.shared.devices.filter(\.online)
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
        let o = Shell.run("/bin/bash", [s] + args, timeout: 600, extra: ["BAEKCO_SERIAL": t, "BAEKCO_ID": d.id]).out
        return o.split(separator: "\n").first.flatMap { Int($0) } ?? 0
    }
    func bring(_ args: [String]) {
        let d = DeviceManager.shared.devices.filter(\.online)
        guard !d.isEmpty else { result = "연결된 기기가 없어요. 먼저 기기를 연결해 주세요."; return }
        working = true; result = ""
        q.async {
            let n = d.reduce(0) { $0 + self.run($1, args) }
            DispatchQueue.main.async { self.working = false; if n == 0 { self.result = "새로 가져올 사진이 없어요" } else { self.done(n) } }
        }
    }
    private func done(_ n: Int) {
        result = n == 1 ? "1장을 가져왔어요. ⌘V로 바로 붙여넣을 수 있어요" : "\(n)장을 가져왔어요"; reload()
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
