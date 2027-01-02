// 인터넷 나눠쓰기. 맥은 유선·USB로 받은 인터넷만 Wi-Fi로 만들 수 있다(Wi-Fi 칩이 하나). Wi-Fi로 받고 있으면 폰 핫스팟으로 안내한다.
import SwiftUI
import Network
import CoreWLAN
import SystemConfiguration

final class NetWatch: ObservableObject {
    static let shared = NetWatch()
    enum Kind: String { case wifi, wired, none }
    @Published private(set) var kind = Kind.none
    @Published private(set) var sharing = false
    private let m = NWPathMonitor()
    private init() { check(); m.pathUpdateHandler = { [weak self] _ in DispatchQueue.main.async { self?.check() } }; m.start(queue: .global()) }
    var info: [String: Any] { ["kind": kind.rawValue, "sharing": sharing] }
    func check() {
        let g = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any], dev = g?["PrimaryInterface"] as? String
        let k: Kind = dev == nil ? .none : dev == CWWiFiClient.shared().interface()?.interfaceName ? .wifi : .wired
        let nat = (NSDictionary(contentsOfFile: "/Library/Preferences/SystemConfiguration/com.apple.nat.plist")?["NAT"] as? [String: Any])?["Enabled"] as? Int == 1
        let s = nat && if_nametoindex("bridge100") != 0
        guard k != kind || s != sharing else { return }
        kind = k; sharing = s; DispatchQueue.main.async { Presenter.shared.sendInfo() }
    }
}

struct NetView: View {
    @ObservedObject private var net = NetWatch.shared
    @EnvironmentObject var dm: DeviceManager
    @State private var editing = false
    @State private var phoneNote = ""
    private let tick = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    private func settings(_ s: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:\(s)")!) }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Header(title: L("인터넷", "Internet"), sub: L("인터넷이 되는 기기 하나로 나머지도 함께 쓰기", "One device online, and the rest join in")) { EmptyView() }
            Panel {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(.system(size: 22, weight: .bold)).tracking(-0.3)
                        Text(sub).font(.system(size: 13.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(alignment: .top, spacing: 12) {
                        node(net.kind == .wifi ? "wifi" : "cable.connector", net.kind == .wifi ? "Wi-Fi" : net.kind == .wired ? L("유선·USB", "Cable") : L("인터넷", "Internet"), net.kind != .none); wire(net.kind != .none)
                        node(net.kind == .wifi ? "iphone.gen3" : "laptopcomputer", net.kind == .wifi ? L("폰 핫스팟", "Phone hotspot") : L("이 맥", "This Mac"), net.kind != .none); wire(net.sharing); node("ipad.and.iphone", L("다른 기기", "Devices"), net.sharing)
                    }
                }
            }
            if net.kind == .wired || net.sharing { mac; phone } else { phone; same; mac }
        }.onReceive(tick) { _ in net.check() }.onAppear { net.check() }
    }
    private var title: String { net.sharing ? L("이 맥이 인터넷을 나누고 있어요", "This Mac is sharing its internet") : net.kind == .none ? L("맥에 인터넷이 없어요", "This Mac is offline") : net.kind == .wifi ? L("지금 Wi-Fi로 쓰고 있어요", "Online over Wi-Fi") : L("이 맥으로 Wi-Fi를 만들 수 있어요", "This Mac can create a Wi-Fi") }
    private var sub: String { net.sharing ? L("다른 기기에서 이 맥의 Wi-Fi 이름을 고르면 돼요.", "Pick this Mac's Wi-Fi name on your other devices.") : net.kind == .none ? L("폰 핫스팟을 켜면 맥도 인터넷을 쓸 수 있어요.", "Turn on your phone's hotspot to get this Mac online.") : net.kind == .wifi ? L("맥은 Wi-Fi로 받은 인터넷을 새 Wi-Fi로 다시 만들지 못해요. 갤럭시는 할 수 있으니 폰으로 나누세요.", "A Mac can't turn the Wi-Fi it uses into another Wi-Fi. A Galaxy phone can, so share from the phone.") : L("유선이나 USB로 받은 인터넷을 Wi-Fi로 나눌 수 있어요.", "Internet from a cable or USB can be shared over Wi-Fi.") }
    private func node(_ i: String, _ t: String, _ on: Bool) -> some View {
        VStack(spacing: 8) { Image(systemName: i).font(.system(size: 22)).frame(height: 28); Text(t).font(.system(size: 12.5, weight: .semibold)).lineLimit(1) }.frame(width: 92).opacity(on ? 1 : 0.4)
    }
    private func wire(_ on: Bool) -> some View { Capsule().fill(on ? Color.green : Color.primary.opacity(0.15)).frame(height: 3).padding(.top, 13) }
    private func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) { Text("\(n)").font(.system(size: 11, weight: .heavy)).frame(width: 20, height: 20).background(Color.primary.opacity(0.12), in: Circle()); Text(t).font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true) }
    }
    private var phone: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("폰으로 나누기", "Share from your phone")).font(.system(size: 17, weight: .bold))
                step(1, L("폰에서 모바일 핫스팟을 켜요. 갤럭시는 Wi-Fi 공유도 켜져 있어야 Wi-Fi를 받으면서 나눌 수 있어요.", "Turn on Mobile Hotspot on the phone. On a Galaxy, keep Wi-Fi sharing on so it stays on Wi-Fi while sharing."))
                step(2, L("맥의 Wi-Fi 목록에서 폰의 핫스팟 이름을 골라요.", "Pick the phone's hotspot in this Mac's Wi-Fi list."))
                HStack(spacing: 8) {
                    if let d = dm.devices.first(where: \.online) { Button(L("폰에서 핫스팟 설정 열기", "Open hotspot settings on the phone")) { open(d) }.buttonStyle(Solid()) }
                    Button(L("맥 Wi-Fi 목록 열기", "Open Wi-Fi list")) { settings("com.apple.wifi-settings-extension") }.buttonStyle(Soft())
                }
                if !phoneNote.isEmpty { Text(phoneNote).font(.system(size: 13)).foregroundStyle(.secondary) }
            }
        }
    }
    private func open(_ d: Device) {
        let n = d.name; guard let t = d.transport else { return }
        DispatchQueue.global().async {
            let r = Shell.run("adb", ["-s", t, "shell", "am", "start", "-a", "com.android.settings.WIFI_TETHER_SETTINGS"], timeout: 6), ok = r.ok && !r.out.contains("Error")
            DispatchQueue.main.async { phoneNote = ok ? L("\(n) 화면에 핫스팟 설정을 열었어요", "Hotspot settings are open on \(n)") : L("폰에서 설정 → 연결 → 모바일 핫스팟 및 테더링을 열어 주세요", "On the phone, open Settings → Connections → Mobile Hotspot and Tethering") }
        }
    }
    private var same: some View {
        Panel {
            HStack(alignment: .top, spacing: 26) {
                WifiCell(editing: $editing)
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("QR로 Wi-Fi 알려 주기", "Share a Wi-Fi by QR")).font(.system(size: 17, weight: .bold))
                    Text(L("다른 폰 카메라로 찍으면 암호를 치지 않고 바로 들어와요. 지금 쓰는 Wi-Fi나 폰 핫스팟을 넣어 두세요.", "Others scan it with a phone camera and join without typing. Save the Wi-Fi you use, or your phone's hotspot.")).font(.system(size: 13.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
    private var mac: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("맥으로 나누기", "Share from this Mac")).font(.system(size: 17, weight: .bold))
                if net.kind == .wired || net.sharing {
                    step(1, L("인터넷 공유 옆의 (i)를 눌러요.", "Click the (i) next to Internet Sharing."))
                    step(2, L("‘다음 기기와 공유’에서 Wi-Fi를 켜고, Wi-Fi 옵션에서 암호를 정해요.", "Under “To devices using”, turn on Wi-Fi and set a password in Wi-Fi Options."))
                    step(3, L("인터넷 공유를 켜요.", "Turn on Internet Sharing."))
                    Button(net.sharing ? L("인터넷 공유 설정", "Internet Sharing settings") : L("인터넷 공유 설정 열기", "Open Internet Sharing")) { settings("com.apple.Sharing-Settings.extension?Internet") }.buttonStyle(Solid())
                } else {
                    Text(L("유선 랜이나 USB로 인터넷을 받으면 이 맥이 Wi-Fi를 만들 수 있어요. 연결하면 여기에 순서가 나와요.", "With internet from Ethernet or USB, this Mac can create a Wi-Fi. Plug in and the steps appear here.")).font(.system(size: 13.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
