// 같은 Wi-Fi에 없는 친구를 위한 Wi-Fi QR. 폰 카메라로 찍으면 바로 그 Wi-Fi에 들어온다(갤럭시·아이폰 공통).
// macOS 에는 앱이 Wi-Fi 를 직접 만드는 공개 기능이 없어서, 집 Wi-Fi나 갤럭시 핫스팟을 쓴다. 암호는 키체인에만 둔다.
import SwiftUI
import Security

final class WifiShare: ObservableObject {
    static let shared = WifiShare()
    struct Net: Codable, Equatable { var name: String, pass: String }
    @Published private(set) var nets: [Net] = []
    @Published var on = false { didSet { if on, !loaded { load() } } }
    private var loaded = false
    private static let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.baekcode.baekco.wifi" + (Bundle.main.bundleIdentifier == "com.baekcode.galaxy-mirroring" ? "" : ".test"), kSecAttrAccount: "networks"]
    private func load() {
        loaded = true; var o: CFTypeRef?
        let s = SecItemCopyMatching(Self.q.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &o)
        if s == errSecSuccess, let d = o as? Data, let n = try? JSONDecoder().decode([Net].self, from: d) { nets = n } else if s != errSecItemNotFound { loaded = false; dlog("wifi keychain read \(s)") }
    }
    func save(_ n: Net) { nets.removeAll { $0.name == n.name }; nets.insert(n, at: 0); store() }
    func remove(_ n: Net) { nets.removeAll { $0 == n }; store() }
    private func store() {
        guard let d = try? JSONEncoder().encode(nets) else { return }
        SecItemDelete(Self.q as CFDictionary); guard !nets.isEmpty else { return }
        let s = SecItemAdd(Self.q.merging([kSecValueData: d, kSecAttrLabel: "BAEKCo Wi-Fi"]) { $1 } as CFDictionary, nil); if s != errSecSuccess { dlog("wifi keychain write \(s)") }
    }
    static func code(_ n: Net) -> String {
        func e(_ s: String) -> String { s.reduce(into: "") { if "\\;,:\"".contains($1) { $0 += "\\" }; $0.append($1) } }
        return n.pass.isEmpty ? "WIFI:T:nopass;S:\(e(n.name));;" : "WIFI:T:WPA;S:\(e(n.name));P:\(e(n.pass));;"
    }
    /// 맥이 최근에 쓴 Wi-Fi 이름(추측이라 고칠 수 있게 칸에만 채운다)
    static func guess(_ done: @escaping (String) -> Void) {
        DispatchQueue.global().async {
            let p = Shell.run("/usr/sbin/networksetup", ["-listallhardwareports"], timeout: 4).out.components(separatedBy: "Hardware Port: ").first { $0.hasPrefix("Wi-Fi") }
            let dev = p?.split(separator: "\n").first { $0.hasPrefix("Device:") }?.dropFirst(7).trimmingCharacters(in: .whitespaces) ?? "en0"
            let l = Shell.run("/usr/sbin/networksetup", ["-listpreferredwirelessnetworks", dev], timeout: 4).out.split(separator: "\n").dropFirst().first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            DispatchQueue.main.async { done(l) }
        }
    }
}

/// QR 하나와 그 아래 설명
struct QRCell: View {
    let step: Int?, title: String, code: String, label: String
    var body: some View {
        VStack(spacing: 9) {
            Image(nsImage: qr(code)).interpolation(.none).resizable().frame(width: 156, height: 156).padding(8).background(.white, in: RoundedRectangle(cornerRadius: 12)).accessibilityLabel(label)
            if let step { HStack(spacing: 6) { Text("\(step)").font(.system(size: 11, weight: .heavy)).frame(width: 18, height: 18).background(Color.primary.opacity(0.14), in: Circle()); Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1) }.frame(maxWidth: 172) }
        }
    }
}
/// Wi-Fi 쪽 칸: 저장된 것이 있으면 QR, 없으면 이름과 암호를 받는다
struct WifiCell: View {
    @ObservedObject private var w = WifiShare.shared
    @Binding var editing: Bool
    @State private var name = ""
    @State private var pass = ""
    private var bad: Bool { name.trimmingCharacters(in: .whitespaces).isEmpty || (!pass.isEmpty && pass.count < 8) }
    private func save() { guard !bad else { return }; w.save(.init(name: name.trimmingCharacters(in: .whitespaces), pass: pass)); pass = ""; editing = false }
    var body: some View {
        if let n = w.nets.first, !editing {
            VStack(spacing: 8) {
                QRCell(step: 1, title: n.name, code: WifiShare.code(n), label: L("Wi-Fi 연결 QR 코드", "Wi-Fi QR code"))
                Menu(L("Wi-Fi 바꾸기", "Change Wi-Fi")) {
                    ForEach(w.nets.dropFirst(), id: \.name) { o in Button(o.name) { w.save(o) } }
                    Button(L("다른 Wi-Fi 추가", "Add another")) { editing = true }
                    Divider(); Button(L("‘\(n.name)’ 지우기", "Remove “\(n.name)”")) { w.remove(n) }
                }.menuStyle(.borderlessButton).fixedSize().font(.system(size: 12))
            }
        } else {
            VStack(alignment: .leading, spacing: 9) {
                Text(L("친구가 들어올 Wi-Fi", "Wi-Fi for friends")).font(.system(size: 14, weight: .semibold))
                TextField(L("Wi-Fi 이름", "Wi-Fi name"), text: $name).textFieldStyle(.roundedBorder)
                SecureField(L("암호", "Password"), text: $pass).textFieldStyle(.roundedBorder).onSubmit(save)
                Text(L("맥이 지금 쓰는 Wi-Fi여야 해요. 암호는 이 맥의 키체인에만 저장돼요.", "Use the Wi-Fi this Mac is on. The password stays in this Mac's keychain.")).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack { Button(L("QR 만들기", "Make QR"), action: save).buttonStyle(Solid()).disabled(bad); if !w.nets.isEmpty { Button(L("취소", "Cancel")) { editing = false }.buttonStyle(Soft()) } }
            }.frame(width: 220).onAppear { WifiShare.guess { if name.isEmpty { name = $0 } } }
        }
    }
}
