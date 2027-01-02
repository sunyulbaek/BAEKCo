// 게임 — 폰을 조이스틱으로. 누가 어느 자리에 앉았는지 한눈에 본다
import SwiftUI

extension Color {
    init(hex: String) { let v = UInt32(hex.dropFirst(), radix: 16) ?? 0xFFFFFF; self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }
}
struct GameView: View {
    @EnvironmentObject var pr: Presenter
    @EnvironmentObject var dm: DeviceManager
    @ObservedObject private var hub = PadHub.shared
    @ObservedObject private var sticks = Sticks.shared
    @ObservedObject private var keys = Keyboards.shared
    @AppStorage("autoPads") private var auto = true
    @State private var pick = 0
    @State private var adding = false
    @ObservedObject private var wifi = WifiShare.shared
    @State private var guest = Presenter.shared.server.guest
    private var game: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.baekcode.baekgame") ?? ["/Applications/BAEKGAME.app"].first { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) } }
    private var hosts: [String] { pr.urls.compactMap { URL(string: $0)?.host } }
    private var url: String { let h = hosts.indices.contains(pick) ? hosts[pick] : hosts.first ?? ""; return h.isEmpty ? "" : "http://\(h):\(pr.server.port)/pad?g=\(guest)" }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Header(title: L("요크", "Yoke"), sub: L("조이스틱, 폰, 키보드로 여러 명이 함께", "Everyone joins in, with controllers, phones and keyboards")) { EmptyView() }
            Panel {
                HStack(spacing: 0) {
                    count(sticks.ready + keys.saved.count + hub.pads.filter { !$0.away }.count, L("준비된 기기", "Ready"), big: true)
                    Divider().frame(height: 44).padding(.horizontal, 22)
                    count(sticks.ready, L("조이스틱", "Controllers")); Spacer().frame(width: 30); count(hub.pads.filter { !$0.away }.count, L("폰", "Phones")); Spacer().frame(width: 30); count(keys.saved.count, L("키보드", "Keyboard"))
                    Spacer()
                }
            }
            Panel {
                VStack(alignment: .leading, spacing: 16) {
                    Toggle(isOn: Binding(get: { pr.padsOn }, set: { pr.setPads($0) })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("폰 조이스틱", "Phone controllers")).font(.system(size: 17, weight: .bold))
                            Text(!pr.padsOn ? L("켜면 폰이 가로 조이스틱이 돼요", "Turns phones into controllers") : hub.pads.isEmpty ? L("켜짐 · 참여한 폰이 아직 없어요", "On · No phones yet") : L("켜짐 · 폰 \(hub.pads.count)대 참여 중", "On · \(hub.pads.count) joined")).font(.system(size: 12.5)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.toggleStyle(.switch)
                    Divider()
                    HStack(spacing: 10) {
                        Circle().fill(hub.linked ? Color.green : Color.primary.opacity(0.25)).frame(width: 8, height: 8)
                        Text(hub.linked ? (hub.title.isEmpty ? L("BAEKGAME과 연결됨", "Connected to BAEKGAME") : "BAEKGAME · \(hub.title)") : L("BAEKGAME이 꺼져 있어요", "BAEKGAME is not running")).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                        Spacer()
                        if !hub.linked, let g = game { Button(L("BAEKGAME 열기", "Open BAEKGAME")) { NSWorkspace.shared.open(g) }.buttonStyle(Soft()) }
                    }
                    Toggle(isOn: $auto) { Text(L("BAEKGAME을 켜면 조이스틱도 함께 켜기", "Turn on with BAEKGAME")).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch).controlSize(.small)
                }
            }
            if pr.padsOn { seats; invite }
            controllers
            KeyboardPanel()
        }.onAppear { pr.refreshURLs() }.onReceive(dm.$network) { _ in pr.refreshURLs() }
    }
    private func count(_ n: Int, _ t: String, big: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)").font(.system(size: big ? 40 : 24, weight: .heavy)).monospacedDigit().foregroundStyle(n > 0 ? .primary : .secondary)
            Text(t).font(.system(size: big ? 15 : 13, weight: .medium)).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }
    private var controllers: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("조이스틱", "Controllers")).font(.system(size: 17, weight: .bold))
                if sticks.list.isEmpty { Text(L("USB 수신기를 꽂거나 블루투스로 연결하면 여기에 나와요.", "Plug in a USB receiver or pair by Bluetooth, and it appears here.")).font(.system(size: 13)).foregroundStyle(.secondary) }
                ForEach(sticks.list) { s in Divider(); StickRow(s: s) }
            }
        }
    }
    @ViewBuilder private var seats: some View {
        if !hub.pads.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 260), spacing: 14)], alignment: .leading, spacing: 14) { ForEach(hub.pads) { SeatCard(p: $0, linked: hub.linked) } }
        }
    }
    private var joyCell: some View {
        VStack(spacing: 8) {
            if url.isEmpty { Text(L("네트워크 없음", "No network")).font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 156, height: 156) }
            else { QRCell(step: wifi.on ? 2 : nil, title: L("조이스틱 열기", "Open controller"), code: url, label: L("조이스틱 초대 QR 코드", "Controller invite QR code")) }
            if hosts.count > 1 { Picker("", selection: $pick) { ForEach(hosts.indices, id: \.self) { Text(hosts[$0]).tag($0) } }.labelsHidden().frame(width: 160) }
        }
    }
    private var invite: some View {
        Panel {
            VStack(alignment: .leading, spacing: 20) {
            if wifi.on { HStack(alignment: .top, spacing: 36) { WifiCell(editing: $adding); joyCell } }
            HStack(alignment: .top, spacing: 22) {
                if !wifi.on { joyCell }
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L("친구 초대", "Invite friends")).font(.system(size: 17, weight: .bold))
                        Text(L("친구 폰 카메라로 QR을 찍으면 앱 없이 바로 조이스틱이 돼요. 갤럭시와 아이폰 모두 되고, 이 맥과 같은 Wi-Fi여야 해요.", "Friends scan this with the phone camera and join right away. No app needed. Works on Galaxy and iPhone on the same Wi-Fi as this Mac.")).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        Button(L("주소 복사", "Copy link")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url, forType: .string) }.buttonStyle(Soft()).disabled(url.isEmpty)
                        Button(L("새 QR", "New code")) { pr.server.renewGuest(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { guest = pr.server.guest } }.buttonStyle(Soft()).help(L("QR을 바꾸고, 예전 QR로 들어온 폰을 내보내요", "Makes a new code and removes phones that used the old one"))
                    }
                    Divider()
                    Toggle(isOn: $wifi.on) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("친구가 같은 Wi-Fi에 없어요", "Friends are not on this Wi-Fi")).font(.system(size: 14, weight: .semibold))
                            Text(L("QR 두 개로 Wi-Fi 연결부터 조이스틱까지 이어져요.", "Two QR codes: first Wi-Fi, then the controller.")).font(.system(size: 13)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.toggleStyle(.switch)
                    if wifi.on { Text(L("Wi-Fi가 없는 곳에서는 내 갤럭시의 모바일 핫스팟을 켜고 맥을 먼저 연결하세요. 조이스틱은 인터넷 없이 돼요. 친구 폰이 인터넷을 쓰면 내 데이터가 나가니, 걱정되면 모바일 데이터를 꺼 두세요.", "No Wi-Fi around? Turn on Mobile Hotspot on your Galaxy and connect this Mac first. Controllers work without the internet. If friends' phones go online they use your data, so turn mobile data off if that matters.")).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    let on = dm.devices.filter(\.online)
                    if !on.isEmpty {
                        Divider()
                        Text(L("연결된 갤럭시", "Connected Galaxy")).font(.system(size: 14, weight: .semibold))
                        ForEach(on) { d in HStack { Button { pr.showPad(on: d) } label: { Label(L("\(d.name)에서 조이스틱 열기", "Open controller on \(d.name)"), systemImage: "gamecontroller.fill") }.buttonStyle(Solid()); InstallButton(d: d) } }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            }
        }
    }
}
struct StickRow: View {
    let s: Stick
    @State private var editing = false
    @State private var name = ""
    var body: some View {
        HStack(spacing: 12) {
            if let n = s.seat, n > 0 { Text("P\(n)").font(.system(size: 17, weight: .heavy)).foregroundStyle(Color(hex: s.color)).frame(width: 32) }
            else { Image(systemName: "gamecontroller.fill").font(.system(size: 17)).foregroundStyle(s.on ? .primary : .tertiary).frame(width: 32) }
            VStack(alignment: .leading, spacing: 2) {
                if editing { TextField(L("이름", "Name"), text: $name).textFieldStyle(.roundedBorder).frame(maxWidth: 200).onSubmit { Sticks.shared.rename(s, name); editing = false } }
                else { Text(s.name).font(.system(size: 14, weight: .semibold)).lineLimit(1) }
                Text(!s.on ? L("연결 안 됨", "Not connected") : (s.wireless ? L("블루투스", "Bluetooth") : "USB") + " · " + (s.active ? L("준비됐어요", "Ready") : L("버튼을 한 번 눌러 주세요", "Press any button"))).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Circle().fill(s.on && s.active ? Color.green : s.on ? .orange : Color.primary.opacity(0.2)).frame(width: 8, height: 8).accessibilityHidden(true)
            if !s.saved { Button(L("등록", "Register")) { Sticks.shared.register(s) }.buttonStyle(Solid()) }
            else if editing { Button(L("취소", "Cancel")) { editing = false }.buttonStyle(Soft()); Button(L("저장", "Save")) { Sticks.shared.rename(s, name); editing = false }.buttonStyle(Solid()) }
            else { Menu { Button(L("이름 바꾸기", "Rename")) { name = s.name; editing = true }; Button(L("등록 해제", "Unregister")) { Sticks.shared.forget(s) } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(L("더 보기", "More")) }
        }.frame(minHeight: 36)
    }
}
struct SeatCard: View {
    let p: PadInfo, linked: Bool
    var body: some View {
        let sat = (p.seat ?? 0) > 0, c = sat ? Color(hex: p.color) : Color.primary.opacity(0.35)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(sat ? "P\(p.seat!)" : L("대기", "Wait")).font(.system(size: 30, weight: .heavy)).foregroundStyle(c)
                Spacer(); Image(systemName: p.web ? "globe" : "iphone.gen3").font(.system(size: 13)).foregroundStyle(.secondary).help(p.web ? L("QR로 들어온 폰", "Joined by QR") : L("BAEKCo 앱", "BAEKCo app"))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(p.away ? L("다시 연결하는 중", "Reconnecting") : sat ? L("준비됐어요", "Ready") : p.seat == 0 ? L("자리가 다 찼어요", "All seats are taken") : linked ? L("자리를 받는 중", "Getting a seat") : L("BAEKGAME을 켜 주세요", "Open BAEKGAME")).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            // 누르는 버튼이 바로 켜진다: 왼쪽 방향, 오른쪽 버튼
            HStack(spacing: 5) {
                ForEach([6, 4, 5, 7, 10, 12, 2, 3, 13, 11, 1, 9, 0, 8], id: \.self) { i in Capsule().fill(p.bits & (1 << UInt32(i)) != 0 ? (sat ? c : Color.primary) : Color.primary.opacity(0.10)).frame(height: 6) }
            }.accessibilityHidden(true)
        }
        .padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(c.opacity(sat ? 0.7 : 0.15), lineWidth: sat ? 2 : 1)).opacity(p.away ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }
}
