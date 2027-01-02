import SwiftUI
import CoreImage.CIFilterBuiltins
import ImageIO

// MARK: 디자인 — 흑백 바탕, 색은 기기 카드에만
struct CardStyle {
    let a: Color, b: Color, dark: Bool
    static let all: [CardStyle] = [
        .init(a: Color(white: 0.16), b: Color(white: 0.05), dark: true),
        .init(a: Color(red: 0.93, green: 0.93, blue: 0.92), b: Color(red: 0.80, green: 0.81, blue: 0.82), dark: false),
        .init(a: Color(red: 0.16, green: 0.36, blue: 0.86), b: Color(red: 0.08, green: 0.20, blue: 0.58), dark: true),
        .init(a: Color(red: 0.84, green: 0.17, blue: 0.16), b: Color(red: 0.62, green: 0.08, blue: 0.10), dark: true),
        .init(a: Color(red: 0.07, green: 0.42, blue: 0.34), b: Color(red: 0.03, green: 0.25, blue: 0.21), dark: true),
        .init(a: Color(red: 0.99, green: 0.80, blue: 0.24), b: Color(red: 0.95, green: 0.67, blue: 0.10), dark: false),
    ]
}
extension Color {
    /// 누르면 일이 일어나는 것에만 쓰는 색
    static let accent = Color(red: 0.184, green: 0.435, blue: 0.929)
    static let panel = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.965, alpha: 1) })
    static let page = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 0.085, alpha: 1) : .white })
}
struct Solid: ButtonStyle {
    var wide = false
    @Environment(\.isEnabled) var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal, 12).frame(height: 34).frame(maxWidth: wide ? .infinity : nil)
            .foregroundStyle(.white).background(Color.accent.opacity(c.isPressed ? 0.75 : on ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).contentShape(Rectangle())
    }
}
struct Soft: ButtonStyle {
    var wide = false
    @Environment(\.isEnabled) var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal, 12).frame(height: 34).frame(maxWidth: wide ? .infinity : nil)
            .foregroundStyle(Color.primary.opacity(on ? 1 : 0.4)).background(Color.primary.opacity(c.isPressed ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(on ? 0.24 : 0.12))).contentShape(Rectangle())
    }
}
/// 지우기, 끊기처럼 조심할 버튼
struct Danger: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal, 12).frame(height: 34).foregroundStyle(Color.red).background(Color.red.opacity(c.isPressed ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.red.opacity(0.45))).contentShape(Rectangle())
    }
}
struct Panel<C: View>: View {
    @ViewBuilder var content: C
    var body: some View { content.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Color.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
}
struct Header<T: View>: View {
    let title: String, sub: String
    @ViewBuilder var trailing: T
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 27, weight: .bold)).tracking(-0.5)
                Text(sub).font(.system(size: 13)).foregroundStyle(.secondary)
            }
            Spacer(); trailing
        }
    }
}
struct Note: View {
    let icon: String, text: String; var color: Color = .orange
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: icon).foregroundStyle(color); Text(text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0) }
            .padding(12).background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

enum Tab: String, CaseIterable { case devices, servers, present, game, net, photos, settings
    var label: String { switch self { case .devices: L("기기", "Devices"); case .present: L("발표", "Present"); case .game: L("요크", "Yoke"); case .net: L("인터넷", "Internet"); case .servers: L("서버", "Servers"); case .photos: L("사진", "Photos"); case .settings: L("설정", "Settings") } }
    var icon: String { switch self { case .devices: "iphone.gen3"; case .present: "text.quote"; case .game: "gamecontroller"; case .net: "wifi"; case .servers: "server.rack"; case .photos: "photo.on.rectangle"; case .settings: "gearshape" } }
}

struct RootView: View {
    @State private var tab = Tab(rawValue: UserDefaults.standard.string(forKey: "openTab") ?? "") ?? .devices
    @State private var opened: String?          // 상세를 보고 있는 기기
    @EnvironmentObject var dm: DeviceManager
    @EnvironmentObject var pr: Presenter
    @EnvironmentObject var side: SideDisplay
    @ObservedObject private var lang = Lang.shared
    @ObservedObject private var hub = PadHub.shared
    @ObservedObject private var sticks = Sticks.shared
    @ObservedObject private var keys = Keyboards.shared
    @ObservedObject private var sv = Servers.shared
    @ObservedObject private var cloud = Cloud.shared
    var online: Int { dm.devices.filter(\.online).count }
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 9) {
                    Tiger(mood: dm.searching ? .searching : online > 0 ? .awake : .asleep, outline: true).frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("BAEKCo").font(.system(size: 18, weight: .heavy)).tracking(-0.4)
                        Text("Connect · Companion").font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary)
                    }
                }.padding(.bottom, 20).padding(.leading, 4)
                ForEach(Tab.allCases, id: \.self) { t in
                    Button { if t == .servers, tab == t { sv.open = nil }; tab = t; opened = nil } label: {
                        HStack(spacing: 10) {
                            Image(systemName: t.icon).font(.system(size: 14)).frame(width: 20)
                            Text(t.label).font(.system(size: 14, weight: tab == t ? .semibold : .regular)); Spacer()
                            if t == .devices && online > 0 { Text("\(online)").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary) }
                            if t == .servers && !cloud.waiting.isEmpty { Text("\(cloud.waiting.count)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(minWidth: 18, minHeight: 18).background(Color.accent, in: Capsule()) }
                            else if t == .servers && !sv.live.isEmpty { Circle().fill(.green).frame(width: 7, height: 7) }
                            if t == .present && (pr.isOn || side.isOn) { Circle().fill(.green).frame(width: 7, height: 7) }
                            if t == .game && hub.pads.count + sticks.ready + keys.saved.count > 0 { Text("\(hub.pads.count + sticks.ready + keys.saved.count)").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary) }
                            else if t == .game && pr.padsOn { Circle().fill(.green).frame(width: 7, height: 7) }
                        }
                        .padding(.horizontal, 10).frame(height: 36).contentShape(Rectangle())
                        .background(tab == t ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }.buttonStyle(.plain).accessibilityAddTraits(tab == t ? .isSelected : [])
                }
                Spacer()
                AccountRow { tab = .settings; opened = nil }.padding(.bottom, 8)
                Text("BAEKCODE").font(.system(size: 10, weight: .heavy)).tracking(1.6).foregroundStyle(.secondary).padding(.leading, 8)
            }
            .padding(.top, 44).padding([.horizontal, .bottom], 14).frame(width: 196).background(Color.panel)
            if tab == .servers, let l = sv.open.flatMap({ sv.live[$0] }) { LiveServerView(live: l).padding(.top, 26).background(Color(red: 0.043, green: 0.043, blue: 0.051)) } else {
            ScrollView {
                Group {
                    switch tab { case .devices:
                        if let d = dm.devices.first(where: { $0.id == opened }) { DeviceDetail(d: d, back: { opened = nil }, toPresent: { tab = .present }) } else { DevicesView(opened: $opened) }
                    case .present: PresentView(); case .game: GameView(); case .net: NetView(); case .servers: ServersView(); case .photos: PhotosView(); case .settings: SettingsView() }
                }.padding(.horizontal, 32).padding(.top, 44).padding(.bottom, 28).frame(maxWidth: 900, alignment: .topLeading).frame(maxWidth: .infinity)
            }.id("\(tab.rawValue)\(opened ?? "")\(lang.english)").background(Color.page)   // 화면이 바뀌면 맨 위부터
            }
        }
        .ignoresSafeArea().frame(minWidth: 820, minHeight: 560)
        .onReceive(NotificationCenter.default.publisher(for: .init("openTab"))) { n in if let s = n.object as? String, let t = Tab(rawValue: s) { tab = t; opened = nil } }
    }
}

// MARK: 기기
struct DevicesView: View {
    @Binding var opened: String?
    @EnvironmentObject var dm: DeviceManager
    @ObservedObject private var hub = PadHub.shared
    @State private var adding = false
    var sub: String {
        if dm.searching { return L("이 Wi-Fi에서 기기를 찾고 있어요", "Looking for devices on this Wi-Fi") }
        let n = dm.devices.filter(\.online).count
        // 조이스틱은 폰 앱이 Wi-Fi로 따로 붙으므로 화면·사진 연결 없이도 된다
        if n == 0, !hub.pads.isEmpty { return L("폰 \(hub.pads.count)대가 조이스틱으로만 연결됐어요. 화면과 사진은 아직 연결되지 않았어요.", "\(hub.pads.count) phone(s) connected as a joystick only. Screen and photos are not connected yet.") }
        return n == 0 ? L("연결된 기기가 없어요", "No device connected") : L("\(n)대 연결됨", "\(n) connected")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Header(title: L("기기", "Devices"), sub: sub) {
                HStack {
                    // 저절로 찾으므로, 끊긴 기기가 있을 때만 보인다
                    if dm.searching || dm.devices.contains(where: { !$0.online }) { Button { dm.search() } label: { Label(dm.searching ? L("찾는 중", "Searching") : L("다시 찾기", "Search again"), systemImage: "arrow.clockwise") }.buttonStyle(Soft()).disabled(dm.searching) }
                    Button { adding = true } label: { Label(L("기기 추가", "Add device"), systemImage: "plus") }.buttonStyle(Solid())
                }
            }
            if dm.toolsMissing { ToolsMissing() }
            if dm.needsAllow { Note(icon: "hand.tap.fill", text: L("폰 화면에 뜬 [USB 디버깅을 허용하시겠습니까?]에서 [항상 허용]을 체크하고 [허용]을 눌러 주세요.", "On the phone, tick Always allow and tap Allow in the USB debugging message."), color: .blue) }
            if dm.blocked {
                Note(icon: "lock.fill", text: L("폰은 찾았는데 맥이 막고 있어요. 시스템 설정 → 개인정보 보호 및 보안 → 로컬 네트워크에서 BAEKCo를 켜 주세요.", "macOS is blocking the connection. Turn on BAEKCo in System Settings → Privacy & Security → Local Network."))
                Button(L("로컬 네트워크 설정 열기", "Open Local Network settings")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!) }.buttonStyle(Soft())
            }
            if let m = dm.message { Note(icon: "info.circle.fill", text: m) }
            ForEach(dm.devices.filter { $0.guest?.ask == true && $0.online }) { AskRole(d: $0) }
            if dm.devices.isEmpty { Empty(adding: $adding) } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 264, maximum: 330), spacing: 20, alignment: .top)], alignment: .leading, spacing: 24) {
                    ForEach(dm.devices) { d in DeviceCard(d: d) { opened = d.id } }
                }
            }
        }.sheet(isPresented: $adding) { AddSheet() }
    }
}
/// 처음 보는 기기: 내 것인지 손님 것인지
struct AskRole: View {
    let d: Device
    @EnvironmentObject var dm: DeviceManager
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("새 기기 ‘\(d.name)’, 어떻게 연결할까요?", "How should “\(d.name)” connect?")).font(.system(size: 16, weight: .bold))
                Text(L("내 기기는 다음부터 바로 연결돼요. 손님 기기는 정한 횟수만 연결되고, 화면과 사진은 그 폰에서 [허용]을 눌러야 볼 수 있어요.", "Your own device reconnects by itself. A guest device connects a set number of times, and its screen and photos open only after someone taps Allow on that phone.")).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(L("내 기기", "My device")) { dm.register(d.id, .mine) }.buttonStyle(Solid())
                    Button(L("손님 · 이번만", "Guest · Once")) { dm.register(d.id, .once) }.buttonStyle(Soft())
                    Button(L("손님 · 5번", "Guest · 5 times")) { dm.register(d.id, .five) }.buttonStyle(Soft())
                }
            }
        }
    }
}
/// 손님 폰의 허용을 기다리거나 거절당했을 때
struct ConsentNote: View {
    let d: Device, kind: Grant
    @ObservedObject private var c = Consent.shared
    var body: some View {
        let k = "\(d.id)|\(kind.rawValue)"
        if c.waiting.contains(k) { Note(icon: "hand.tap.fill", text: L("\(d.name) 화면에서 [허용]을 눌러 주세요.", "Tap Allow on \(d.name)."), color: .blue) }
        else if c.refused.contains(k) { Note(icon: "hand.raised.fill", text: L("폰에서 허용하지 않았어요.", "The request was declined on the phone.")) }
    }
}
struct ToolsMissing: View {
    let cmd = "brew install scrcpy && brew install --cask android-platform-tools"
    var body: some View {
        Note(icon: "wrench.fill", text: L("처음 한 번 설치가 필요해요. 아래 명령을 터미널에 붙여 넣고 앱을 다시 열어 주세요.", "One-time setup: paste this command into Terminal, then reopen the app."))
        HStack { Text(cmd).font(.system(size: 12, design: .monospaced)).textSelection(.enabled); Button(L("복사", "Copy")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(cmd, forType: .string) }.buttonStyle(Soft()) }
    }
}
struct Empty: View {
    @Binding var adding: Bool
    @EnvironmentObject var dm: DeviceManager
    var body: some View {
        VStack(spacing: 14) {
            Tiger(mood: dm.searching ? .searching : .asleep, outline: true).frame(width: 120, height: 120)
            Text(L("갤럭시를 연결해 보세요", "Connect your Galaxy")).font(.system(size: 19, weight: .bold))
            Text(L("QR을 찍거나 케이블을 꽂으면 돼요. 내 기기는 다음부터 바로 연결돼요.", "Scan a QR code or plug in a cable. Your own devices reconnect by themselves.")).foregroundStyle(.secondary)
            Button(L("기기 연결하기", "Connect a device")) { adding = true }.buttonStyle(Solid())
        }.frame(maxWidth: .infinity).padding(.vertical, 56)
    }
}
/// 목록의 카드. 카드를 누르면 상세로 들어가고, 바로 하는 일은 아래 스위치와 버튼으로만 한다
struct DeviceCard: View {
    let d: Device, open: () -> Void
    @EnvironmentObject var dm: DeviceManager
    @EnvironmentObject var pr: Presenter
    @State private var hover = false
    var body: some View {
        VStack(spacing: 12) {
            Button(action: open) { CardFace(d: d, arrow: true).brightness(hover ? 0.04 : 0).scaleEffect(hover ? 1.012 : 1).animation(.easeOut(duration: 0.14), value: hover) }
                .buttonStyle(CardPress()).onHover { hover = $0 }.help(L("자세히 보기", "Details"))
                .accessibilityLabel("\(d.name), \(d.link?.label ?? L("연결 안 됨", "Not connected"))").accessibilityHint(L("자세히 보기", "Details"))
                .contextMenu {
                    Button(L("자세히 보기", "Details"), action: open)
                    if dm.mirroring.contains(d.id) { Button(L("화면 창 앞으로 가져오기", "Bring window to front")) { dm.focus(d) } }
                }
            HStack(spacing: 10) {
                MirrorToggle(d: d)
                Spacer()
                if d.guest == nil { Button { pr.show(on: d) } label: { Label(L("대본", "Script"), systemImage: "text.quote") }.buttonStyle(Soft()).disabled(!d.online).help(L("이 폰에서 발표 대본 열기", "Open the script on this phone")) }
                else { Button { pr.showPad(on: d) } label: { Label(L("조이스틱", "Controller"), systemImage: "gamecontroller") }.buttonStyle(Soft()).disabled(!d.online) }
            }.padding(.horizontal, 4)
            if d.guest != nil { ConsentNote(d: d, kind: .screen) }
        }
    }
}
struct CardPress: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { c.label.opacity(c.isPressed ? 0.8 : 1).contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous)) }
}
struct MirrorToggle: View {
    let d: Device; var label = true
    @EnvironmentObject var dm: DeviceManager
    var body: some View {
        let wait = dm.starting.contains(d.id)
        Toggle(isOn: Binding(get: { wait || dm.mirroring.contains(d.id) }, set: { dm.setMirror(d, $0) })) { Text(wait ? L("여는 중", "Opening") : L("화면 보기", "View screen")).font(.system(size: 13, weight: .medium)) }
            .toggleStyle(.switch).labelsHidden(!label).disabled(!d.online)
    }
}
extension View { @ViewBuilder func labelsHidden(_ hide: Bool) -> some View { if hide { labelsHidden() } else { self } } }
struct CardFace: View {
    let d: Device; var arrow = false
    @EnvironmentObject var dm: DeviceManager
    var body: some View {
        let s = CardStyle.all[d.color % CardStyle.all.count], ink: Color = s.dark ? .white : .black
        VStack(alignment: .leading) {
            HStack(alignment: .top) {
                Tiger(mood: dm.starting.contains(d.id) ? .searching : d.online ? .awake : .asleep, outline: !s.dark).frame(width: 46, height: 46)
                Spacer()
                HStack(spacing: 5) {
                    Circle().fill(d.online ? Color.green : ink.opacity(0.35)).frame(width: 7, height: 7)
                    Text(d.link?.label ?? L("연결 안 됨", "Not connected")).font(.system(size: 12, weight: .semibold))
                }.padding(.horizontal, 9).padding(.vertical, 5).background(ink.opacity(0.13), in: Capsule())
            }
            Spacer()
            HStack(spacing: 6) {
                Text(d.name).font(.system(size: 19, weight: .bold)).tracking(-0.3).lineLimit(1)
                if arrow { Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).opacity(0.55) }
            }
            HStack {
                if !d.model.isEmpty { Text(d.model).font(.system(size: 12)).opacity(0.7) }
                if let g = d.guest { Text(g.label).font(.system(size: 11, weight: .bold)).padding(.horizontal, 7).padding(.vertical, 3).background(ink.opacity(0.16), in: Capsule()) }
                Spacer()
                if let b = d.battery { Label("\(b)%", systemImage: b > 60 ? "battery.100" : b > 25 ? "battery.50" : "battery.25").font(.system(size: 12, weight: .medium)).opacity(0.85) }
            }
        }
        .foregroundStyle(ink).padding(17).frame(height: 168)
        .background(LinearGradient(colors: [s.a, s.b], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(d.online ? 0.16 : 0), radius: 10, y: 5).opacity(d.online ? 1 : 0.55)
    }
}

// MARK: 기기 상세
/// 이름 바꾸기: 평소에는 글자, [바꾸기]를 누르면 칸이 된다
struct NameField: View {
    let label: String, value: String, save: (String) -> Void
    @State private var on = false
    @State private var t = ""
    @FocusState private var f: Bool
    private func done() { save(t); on = false }
    var body: some View {
        HStack(spacing: 8) {
            if on {
                TextField(label, text: $t).textFieldStyle(.roundedBorder).focused($f).onSubmit(done).onExitCommand { on = false }
                Button(L("취소", "Cancel")) { on = false }.buttonStyle(Soft()); Button(L("저장", "Save"), action: done).buttonStyle(Solid())
            } else {
                VStack(alignment: .leading, spacing: 2) { Text(label).font(.system(size: 12)).foregroundStyle(.secondary); Text(value).font(.system(size: 14, weight: .semibold)).lineLimit(1) }
                Spacer(); Button(L("바꾸기", "Edit")) { t = value; on = true; f = true }.buttonStyle(Soft())
            }
        }
    }
}
struct DeviceDetail: View {
    let d: Device, back: () -> Void, toPresent: () -> Void
    @EnvironmentObject var dm: DeviceManager
    @EnvironmentObject var pr: Presenter
    @EnvironmentObject var side: SideDisplay
    @State private var opening = false
    @State private var asking = false
    @EnvironmentObject var ph: Photos
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Button(action: back) { Label(L("기기", "Devices"), systemImage: "chevron.left").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary).frame(height: 26).contentShape(Rectangle()) }
                .buttonStyle(.plain).keyboardShortcut("[", modifiers: .command)
            CardFace(d: d).frame(maxWidth: 330)
            NameField(label: L("이름", "Name"), value: d.name) { dm.rename(d.id, $0) }.frame(maxWidth: 330)
            if d.guest?.ask == true { AskRole(d: d) }
            if !d.online {
                Note(icon: "bolt.horizontal.circle.fill", text: L("지금은 연결돼 있지 않아요. 케이블을 꽂거나, 폰 화면을 켜고 [다시 찾기]를 눌러 주세요. 밖에서는 폰의 Tailscale을 켜 주세요.", "Not connected right now. Plug in a cable, or wake the phone and press Search again. Away from home, turn on Tailscale on the phone."))
                Button { dm.search() } label: { Label(dm.searching ? L("찾는 중", "Searching") : L("다시 찾기", "Search again"), systemImage: "arrow.clockwise") }.buttonStyle(Solid()).disabled(dm.searching)
            }
            Panel {
                VStack(spacing: 14) {
                    row("iphone.gen3", L("화면 보기", "View screen"), dm.mirroring.contains(d.id) ? L("맥에서 이 폰을 보고 조작하는 중이에요", "This phone is open on your Mac") : L("폰 화면을 맥에서 보고 조작해요", "See and control the phone from your Mac")) {
                        if dm.mirroring.contains(d.id) { Button(L("창 앞으로", "Bring to front")) { dm.focus(d) }.buttonStyle(Soft()).help(L("화면 창을 맨 앞으로 가져와요", "Brings the phone window to the front")) }
                        MirrorToggle(d: d, label: false).accessibilityLabel(L("화면 보기", "View screen"))
                    }
                    if d.guest != nil { ConsentNote(d: d, kind: .screen) }
                    if d.guest == nil {
                    Divider()
                    row("text.quote", L("발표 대본", "Presentation script"), L("슬라이드를 넘기면 폰의 대본도 같이 넘어가요", "The script follows your slides")) {
                        Button(L("폰에서 열기", "Open on phone")) { pr.show(on: d) }.buttonStyle(Soft()).disabled(!d.online).accessibilityLabel(L("발표 대본 폰에서 열기", "Open the script on the phone"))
                    }
                    Divider()
                    row("rectangle.and.hand.point.up.left", L("화면과 트랙패드", "Screen and trackpad"), L("폰에서 맥 화면을 보며 조종하거나, 폰을 두 번째 모니터로 써요", "Control the Mac from the phone, or use the phone as a second display")) {
                        Button(opening ? L("여는 중", "Opening") : L("폰에서 열기", "Open on phone")) { showSide() }.buttonStyle(Soft()).disabled(!d.online || opening).accessibilityLabel(L("화면과 트랙패드 폰에서 열기", "Open screen and trackpad on the phone"))
                    }
                    }
                    Divider()
                    row("gamecontroller", L("요크", "Yoke"), L("폰을 가로로 들고 BAEKGAME을 조종해요", "Hold the phone sideways to control BAEKGAME")) {
                        Button(L("폰에서 열기", "Open on phone")) { pr.showPad(on: d) }.buttonStyle(Soft()).disabled(!d.online).accessibilityLabel(L("요크 폰에서 열기", "Open Yoke on the phone"))
                    }
                    Divider()
                    row("photo.on.rectangle", L("사진과 파일", "Photos and files"), ph.result.isEmpty ? L("보낸 파일은 폰의 Download 폴더에 저장돼요", "Files you send go to the phone’s Download folder") : ph.result) {
                        if ph.working { ProgressView().controlSize(.small) }
                        Button(L("최근 사진 20장 가져오기", "Get 20 latest photos")) { Consent.shared.need(.files, d) { ph.bring(["recent", "20"], only: d) } }.buttonStyle(Soft()).disabled(!d.online || ph.working)
                        Button(L("파일 보내기", "Send files")) { ph.send(to: d) }.buttonStyle(Soft()).disabled(!d.online || ph.working)
                    }
                    if d.guest != nil { ConsentNote(d: d, kind: .files) }
                }
            }
            if d.guest == nil { Button(action: toPresent) { HStack(spacing: 4) { Text(L("대본과 보조 모니터 설정은 [발표]에 있어요", "Script and display settings are in Present")); Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)) }.font(.system(size: 12.5)).foregroundStyle(.secondary).contentShape(Rectangle()) }.buttonStyle(.plain) }
            Panel {
                VStack(spacing: 14) {
                    info(L("연결", "Connection")) { Text(d.online ? "\(d.link?.label ?? "")\(d.usb == nil ? " · \(d.wifi?.components(separatedBy: ":").first ?? "")" : "")" : L("연결 안 됨", "Not connected")).textSelection(.enabled) }
                    Divider()
                    info(L("등록", "Registered as")) {
                        Picker("", selection: Binding(get: { d.guest == nil ? 0 : 1 }, set: { dm.register(d.id, $0 == 0 ? .mine : .once) })) { Text(L("내 기기", "My device")).tag(0); Text(d.guest.map { $0.ask ? L("손님 기기", "Guest") : $0.label } ?? L("손님 기기", "Guest")).tag(1) }.labelsHidden().fixedSize()
                    }
                    if d.guest == nil {
                    Divider()
                    info(L("폰의 BAEKCo 앱", "BAEKCo on the phone")) {
                        if d.online { Text(d.app == 0 ? L("설치 안 됨", "Not installed") : "1.\(d.app)" + (d.app >= PhoneApp.version ? L(" · 최신", " · Up to date") : "")); InstallButton(d: d) } else { Text(L("연결하면 보여요", "Shown when connected")) }
                    }
                    }
                    Divider()
                    info(L("카드 색", "Card color")) {
                        HStack(spacing: 9) {
                            ForEach(CardStyle.all.indices, id: \.self) { i in
                                Button { dm.recolor(d, i) } label: {
                                    Circle().fill(LinearGradient(colors: [CardStyle.all[i].a, CardStyle.all[i].b], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 20, height: 20)
                                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.25))).padding(3)
                                        .overlay(Circle().strokeBorder(Color.primary, lineWidth: d.color % CardStyle.all.count == i ? 2 : 0)).contentShape(Circle())
                                }.buttonStyle(.plain).accessibilityLabel([L("검정", "Black"), L("은색", "Silver"), L("파랑", "Blue"), L("빨강", "Red"), L("초록", "Green"), L("노랑", "Yellow")][i]).accessibilityAddTraits(d.color % CardStyle.all.count == i ? .isSelected : [])
                            }
                        }
                    }
                }
            }
            Button(L("이 기기 삭제", "Remove this device")) { asking = true }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(.red)
                .confirmationDialog(L("이 기기를 삭제할까요?", "Remove this device?"), isPresented: $asking) {
                    Button(L("삭제", "Remove"), role: .destructive) { back(); dm.forget(d) }; Button(L("취소", "Cancel"), role: .cancel) {}
                } message: { Text(L("더는 자동으로 연결되지 않아요. 폰의 사진과 앱은 그대로예요. 언제든 다시 추가할 수 있어요.", "It will stop connecting by itself. Photos and apps on the phone stay. You can add it again any time.")) }
        }
    }
    /// 보조 모니터가 준비되면 폰에 띄우고, 허용이 필요하면 안내가 있는 [발표]로 보낸다
    private func showSide() {
        opening = true; pr.set(true)
        func wait(_ n: Int) {
            if pr.isOn { opening = false; pr.open(on: d, screen: true) } else if n == 0 { opening = false } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { wait(n - 1) } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { wait(15) }
    }
    private func row<C: View>(_ icon: String, _ t: String, _ s: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 17)).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) { Text(t).font(.system(size: 15, weight: .semibold)); Text(s).font(.system(size: 12.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 10); c()
        }.frame(minHeight: 40)
    }
    private func info<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 10) { Text(t).foregroundStyle(.secondary); Spacer(); c() }.font(.system(size: 13)).frame(minHeight: 26)
    }
}

struct AddSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var dm: DeviceManager
    @StateObject private var pair = QRPair()
    @State private var way = 0
    @State private var role = Role.mine
    @State private var more = false
    @State private var ip = ""
    @State private var code = ""
    @State private var busy = false
    @State private var note = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { Tiger(outline: true).frame(width: 34); Text(L("기기 추가", "Add a device")).font(.system(size: 21, weight: .bold)); Spacer(); Button(L("닫기", "Close")) { dismiss() }.buttonStyle(Soft()).keyboardShortcut(.cancelAction) }
            Picker("", selection: $way) { Text("QR").tag(0); Text(L("케이블", "Cable")).tag(1); Text("iPhone · iPad").tag(4) }.pickerStyle(.segmented).labelsHidden()
            VStack(alignment: .leading, spacing: 14) {
                switch way {
                case 0: qrWay
                case 1:
                    step(1, L("갤럭시에서 [설정 → 휴대전화 정보 → 소프트웨어 정보 → 빌드번호]를 7번 눌러요", "On the Galaxy, open Settings → About phone → Software information and tap Build number 7 times"))
                    step(2, L("[설정 → 개발자 옵션 → USB 디버깅]을 켜요", "Turn on Settings → Developer options → USB debugging"))
                    step(3, L("케이블로 맥에 꽂고, 폰에 뜬 창에서 [항상 허용]과 [허용]을 눌러요", "Plug it into the Mac, then tick Always allow and tap Allow on the phone"))
                    Text(L("Wi-Fi가 없어도 되고 화면도 가장 빨라요. 1번과 2번은 처음 한 번만 하면 돼요.", "Works without Wi-Fi and gives the fastest picture. Steps 1 and 2 are needed only once.")).foregroundStyle(.secondary)
                case 3:
                    HStack { TextField(L("IP 주소 (무선 페어링이면 IP:포트)", "IP address (IP:port to pair)"), text: $ip); TextField(L("페어링 코드 6자리 (없으면 비워 두기)", "6-digit pairing code (optional)"), text: $code) }.textFieldStyle(.roundedBorder)
                    HStack { Button(busy ? L("연결하는 중", "Connecting") : L("연결", "Connect")) { manual() }.buttonStyle(Solid()).disabled(ip.isEmpty || busy); Text(note).foregroundStyle(.secondary) }
                    Text(L("맥과 폰에 Tailscale이 있으면 폰의 100.x.x.x 주소를 넣으세요. Wi-Fi가 서로 달라도 연결돼요.", "With Tailscale on both, enter the phone’s 100.x.x.x address. It works even on different networks.")).foregroundStyle(.secondary)
                default:
                    step(1, L("발표 대본은 [발표]를, 조이스틱은 [요크]를 켜요", "Turn on Present for the script, or Yoke for the controller"))
                    step(2, L("아이폰·아이패드 카메라로 QR을 찍어요", "Scan the QR code with the iPhone or iPad camera"))
                    Text(L("앱을 깔지 않아도 돼요. 맥과 같은 Wi-Fi이거나 맥이 아이폰 핫스팟에 연결돼 있어야 해요. 아이폰 화면을 맥에서 조작하는 것은 Apple이 막아 둬서 할 수 없어요.", "No app needed. Use the same Wi-Fi, or connect the Mac to the iPhone’s hotspot. Apple does not let other apps control an iPhone from the Mac.")).foregroundStyle(.secondary)
                }
            }.font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            // 자주 쓰지 않는 길은 여기에 모은다
            Button(way == 3 ? L("QR로 돌아가기", "Back to QR") : L("다른 Wi-Fi에 있는 폰은 주소로 연결 (Tailscale)", "Phone on another network? Use its address (Tailscale)")) { way = way == 3 ? 0 : 3 }.buttonStyle(.link).font(.system(size: 12.5))
        }.padding(24).frame(width: 600, height: 470).onAppear { pair.start { role } }.onDisappear { pair.stop() }
    }
    @ViewBuilder private var qrWay: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(spacing: 10) {
                ZStack {
                    Image(nsImage: qr(pair.code)).interpolation(.none).resizable().frame(width: 190, height: 190).padding(10).background(.white, in: RoundedRectangle(cornerRadius: 14)).opacity(pair.step == .waiting ? 1 : 0.12).accessibilityLabel(L("기기 연결 QR 코드", "Device QR code"))
                    switch pair.step {
                    case .waiting: EmptyView()
                    case .pairing, .joining: ProgressView()
                    case .done: Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundStyle(.green)
                    case .failed: Image(systemName: "arrow.clockwise.circle.fill").font(.system(size: 56)).foregroundStyle(.orange)
                    }
                }
                Text(status).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center).frame(width: 210)
                switch pair.step { case .failed: Button(L("새 QR로 다시", "Try a new code")) { pair.start { role } }.buttonStyle(Soft()); case .done: Button(L("완료", "Done")) { dismiss() }.buttonStyle(Solid()).keyboardShortcut(.defaultAction); default: EmptyView() }
            }
            VStack(alignment: .leading, spacing: 13) {
                Picker("", selection: $role) { Text(L("내 기기", "Mine")).tag(Role.mine); Text(L("손님 · 이번만", "Guest · Once")).tag(Role.once); Text(L("손님 · 5번", "Guest · 5×")).tag(Role.five) }.pickerStyle(.segmented).labelsHidden()
                Text(role == .mine ? L("다음부터는 저절로 연결돼요.", "Reconnects by itself from now on.") : L("화면과 사진은 그 폰에서 [허용]을 눌러야 볼 수 있어요.", "Its screen and photos open only after Allow is tapped on that phone.")).foregroundStyle(.secondary)
                step(1, L("맥과 같은 Wi-Fi에 연결해요", "Join the same Wi-Fi as this Mac"))
                step(2, L("폰에서 [설정 → 개발자 옵션 → 무선 디버깅]을 켜고 글자를 눌러 들어가요", "On the phone, turn on Settings → Developer options → Wireless debugging and open it"))
                step(3, L("[QR 코드로 기기 페어링]을 눌러 왼쪽 QR을 찍어요", "Tap Pair device with QR code and scan the code"))
                Text(L("일반 카메라로 찍으면 연결되지 않아요. 개발자 옵션이 없으면 [설정 → 휴대전화 정보 → 소프트웨어 정보 → 빌드번호]를 7번 눌러 주세요.", "The normal camera app will not work here. No Developer options? Tap Build number 7 times in Settings → About phone → Software information.")).font(.system(size: 12)).foregroundStyle(.secondary)
                if role != .mine { Text(L("조이스틱만 쓸 친구는 여기 말고 [요크]의 QR을 찍으면 끝이에요.", "Friends who only need the controller can just scan the code in Yoke.")).font(.system(size: 12, weight: .semibold)) }
            }
        }
    }
    private var status: String {
        switch pair.step {
        case .waiting: L("폰을 기다리고 있어요", "Waiting for the phone")
        case .pairing: L("폰을 찾았어요", "Phone found")
        case .joining: L("연결하는 중이에요", "Connecting")
        case .done(let s): L("연결됐어요 · \(dm.devices.first { $0.id == s }?.name ?? "폰")", "\(dm.devices.first { $0.id == s }?.name ?? "Phone") is connected")
        case .failed: L("연결하지 못했어요. 폰의 무선 디버깅 화면을 켠 채로 다시 해 주세요.", "Could not connect. Keep the Wireless debugging screen open and try again.")
        }
    }
    private func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) { Text("\(n)").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.page).frame(width: 21, height: 21).background(Color.primary, in: Circle()); Text(t) }
    }
    private func manual() {
        busy = true; note = ""
        let end: (Bool) -> Void = { ok in busy = false; note = ok ? L("연결됐어요", "Connected") : L("연결하지 못했어요. 주소를 확인해 주세요.", "Could not connect. Check the address."); if ok { dismiss() } }
        let t = ip.trimmingCharacters(in: .whitespaces)
        if code.isEmpty { dm.connectTo(t, done: end) } else { dm.pair(t, code: code.trimmingCharacters(in: .whitespaces), done: end) }
    }
}

// MARK: 발표
func relaunchApp() {
    let p = Shell.make("/bin/sh", ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; open \"$0\"", Bundle.main.bundlePath])
    try? p?.run(); NSApp.terminate(nil)
}
func qr(_ s: String) -> NSImage {
    let f = CIFilter.qrCodeGenerator(); f.message = Data(s.utf8); f.correctionLevel = "M"
    guard let o = f.outputImage?.transformed(by: .init(scaleX: 10, y: 10)), let c = CIContext().createCGImage(o, from: o.extent) else { return NSImage() }
    return NSImage(cgImage: c, size: o.extent.size)
}
struct PresentView: View {
    @EnvironmentObject var pr: Presenter
    @EnvironmentObject var side: SideDisplay
    @EnvironmentObject var dm: DeviceManager
    @ObservedObject private var pen = PenInput.shared
    @State private var pick = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Header(title: L("발표", "Present"), sub: L("맥에는 슬라이드, 폰·태블릿에는 대본", "Slides on the Mac, script on your phone or tablet")) { EmptyView() }
            Panel {
                VStack(alignment: .leading, spacing: 16) {
                    Toggle(isOn: Binding(get: { pr.isOn }, set: { pr.set($0) })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("발표 대본", "Presentation script")).font(.system(size: 17, weight: .bold))
                            Text(pr.isOn ? (pr.viewers == 0 ? L("켜짐 · 아직 보고 있는 기기가 없어요", "On · No one is viewing yet") : L("켜짐 · \(pr.viewers)대에서 보는 중", "On · Open on \(pr.viewers)")) : L("슬라이드를 넘기면 대본도 같이 넘어가요", "The script follows your slides")).font(.system(size: 12.5)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.toggleStyle(.switch)
                    Picker(L("대본 출처", "Script from"), selection: $pr.source) { ForEach(ScriptSource.allCases.filter(\.installed)) { Text($0.label).tag($0) } }.pickerStyle(.segmented).frame(maxWidth: 440)
                    if pr.source == .text {
                        TextEditor(text: $pr.text).font(.system(size: 13)).frame(height: 120).scrollContentBackground(.hidden).padding(8).background(Color.page, in: RoundedRectangle(cornerRadius: 10))
                        Text(L("슬라이드마다 --- 한 줄로 나눠 주세요. Google Slides처럼 자동으로 읽지 못하는 발표에 써요. 폰의 [다음]을 누르면 대본만 넘어가요.", "Separate slides with a line of ---. Use this for tools like Google Slides. Next on the phone moves only the script.")).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    if pr.isOn { Divider(); live }
                }
            }
            Panel {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: Binding(get: { side.isOn }, set: { side.set($0); if $0 { pr.set(true) } })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("보조 모니터", "Second display")).font(.system(size: 17, weight: .bold))
                            Text(side.isOn ? L("켜짐 · 마우스를 맥 화면 밖으로 넘기면 보조 모니터로 가요", "On · Move the pointer past the edge of the Mac screen") : L("폰이나 태블릿을 맥의 두 번째 화면으로 써요", "Use a phone or tablet as a second screen")).font(.system(size: 12.5)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.toggleStyle(.switch)
                    if side.needsPermission {
                        Note(icon: "lock.fill", text: L("처음 한 번 허용이 필요해요. [설정 열기]를 눌러 목록에서 BAEKCo를 켜고, [앱 다시 열기]를 눌러 주세요.", "One-time permission: press Open settings, turn on BAEKCo, then press Reopen app."), color: .blue)
                        HStack {
                            Button(L("설정 열기", "Open settings")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }.buttonStyle(Solid())
                            Button(L("앱 다시 열기", "Reopen app")) { relaunchApp() }.buttonStyle(Soft())
                        }
                    }
                    if let e = side.error { Note(icon: "exclamationmark.triangle.fill", text: e) }
                    HStack {
                        Picker(L("크기", "Size"), selection: $side.size) { ForEach(DisplaySize.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented).frame(width: 230)
                        Spacer()
                        if side.isOn { Button(L("디스플레이 배치", "Arrange displays")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension")!) }.buttonStyle(Soft()) }
                    }
                    if side.isOn {
                        ForEach(dm.devices.filter { $0.online && $0.guest == nil }) { d in
                            HStack { Button { pr.open(on: d, screen: true) } label: { Label(L("\(d.name)에서 보조 모니터 열기", "Open display on \(d.name)"), systemImage: "rectangle.on.rectangle") }.buttonStyle(Solid()); InstallButton(d: d) }
                        }
                        Toggle(isOn: $pen.allowed) {
                            VStack(alignment: .leading, spacing: 3) { Text(L("S펜과 터치로 조작", "Control with S Pen and touch")).font(.system(size: 14, weight: .semibold)); Text(L("폰 앱에서 그리거나 누르면 보조 모니터에 그대로 입력돼요", "Drawing and taps in the phone app go to the second display")).font(.system(size: 12.5)).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading)
                        }.toggleStyle(.switch)
                        if pen.allowed && !pen.trusted {
                            Note(icon: "hand.draw.fill", text: L("그리려면 처음 한 번 허용이 필요해요. [허용하기]를 누르고, 손쉬운 사용 목록에서 BAEKCo를 켜 주세요.", "One-time permission for drawing: press Allow and turn on BAEKCo under Accessibility."), color: .blue)
                            Button(L("허용하기", "Allow")) { pen.ask() }.buttonStyle(Solid())
                        }
                        Note(icon: "arrow.left.arrow.right", text: L("PowerPoint 슬라이드가 폰에 나오면 맥의 발표자 화면 위쪽에서 [디스플레이 바꾸기(Swap Displays)]를 누르세요. 대본만 볼 거라면 보조 모니터는 꺼도 돼요.", "If the slides appear on the phone, press Swap Displays at the top of PowerPoint’s presenter view. If you only need the script, keep this off."), color: .blue)
                        Text(L("다른 기기에서는 위의 QR로 연 다음 오른쪽 위 ▣를 누르세요.", "On other devices, scan the code above, then press ▣ at the top right.")).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
            }
        }.onAppear { pr.refreshURLs() }.onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in pen.check() }.onReceive(dm.$network) { _ in pr.refreshURLs() }
    }
    @ViewBuilder var live: some View {
        let url = pr.urls.indices.contains(pick) ? pr.urls[pick] : pr.urls.first ?? ""
        HStack(alignment: .top, spacing: 22) {
            VStack(spacing: 8) {
                if url.isEmpty { Text(L("네트워크 없음", "No network")).font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 156, height: 156) }
                else { Image(nsImage: qr(url)).interpolation(.none).resizable().frame(width: 156, height: 156).padding(8).background(.white, in: RoundedRectangle(cornerRadius: 12)).accessibilityLabel(L("발표 대본 QR 코드", "Script QR code")) }
                Text(L("카메라로 찍으면 바로 열려요", "Scan with the camera")).font(.system(size: 12)).foregroundStyle(.secondary)
                if pr.urls.count > 1 { Picker("", selection: $pick) { ForEach(pr.urls.indices, id: \.self) { Text(URL(string: pr.urls[$0])?.host ?? "").tag($0) } }.labelsHidden().frame(width: 160) }
                Button(L("주소 복사", "Copy link")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url, forType: .string) }.buttonStyle(Soft()).disabled(url.isEmpty)
            }
            VStack(alignment: .leading, spacing: 12) {
                ForEach(dm.devices.filter { $0.online && $0.guest == nil }) { d in
                    HStack {
                        Button { pr.open(on: d) } label: { Label(L("\(d.name)에서 열기", "Open on \(d.name)"), systemImage: "iphone.gen3.radiowaves.left.and.right") }.buttonStyle(Solid())
                        InstallButton(d: d)
                    }
                }
                ScriptPreview(s: pr.slide)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
/// 폰 앱이 없거나 오래됐을 때만 보인다
struct InstallButton: View {
    @EnvironmentObject var dm: DeviceManager
    let d: Device
    var body: some View {
        if PhoneApp.file != nil && d.app < PhoneApp.version {
            Button(dm.installing.contains(d.id) ? L("설치하는 중", "Installing") : d.app == 0 ? L("폰에 앱 설치", "Install app") : L("앱 업데이트", "Update app")) { dm.installApp(d) { _ in } }.buttonStyle(Soft()).disabled(dm.installing.contains(d.id))
        }
    }
}
struct ScriptPreview: View {
    let s: Slide
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch s.status {
            case "ok":
                Text("\(s.index) / \(s.count)  \(s.title)").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
                Text(s.notes.isEmpty ? L("이 슬라이드에는 대본이 없어요", "No notes on this slide") : s.notes).font(.system(size: 14)).lineLimit(7).foregroundStyle(s.notes.isEmpty ? .secondary : .primary)
                if !s.live { Text(L("미리보기예요. 슬라이드 쇼를 시작하면 시간을 재고, 폰에서 넘길 수 있어요.", "Preview. Start the slide show to run the timer and change slides from the phone.")).font(.system(size: 12)).foregroundStyle(.secondary) }
            case "denied":
                Text(L("발표 앱을 읽으려면 허용이 필요해요", "Permission is needed to read your slides")).font(.system(size: 14, weight: .semibold))
                Button(L("자동화 설정 열기", "Open Automation settings")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) }.buttonStyle(Soft())
            case "none": Text(L("열려 있는 발표 파일이 없어요", "No presentation is open")).foregroundStyle(.secondary)
            default: Text(L("발표 앱에서 파일을 열면 대본이 나와요", "Open a presentation to see its script")).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading).padding(14).background(Color.page, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: 사진
struct PhotosView: View {
    @EnvironmentObject var ph: Photos
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Header(title: L("사진", "Photos"), sub: L("폰 사진과 카카오톡으로 받은 사진을 맥으로", "Phone and KakaoTalk photos on your Mac")) { Button(L("폴더 열기", "Open folder")) { ph.openFolder() }.buttonStyle(Soft()) }
            Panel {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: $ph.auto) {
                        VStack(alignment: .leading, spacing: 3) { Text(L("자동으로 가져오기", "Import automatically")).font(.system(size: 17, weight: .bold)); Text(L("내 기기의 새 사진과 스크린샷이 몇 초 안에 맥에 저장돼요", "New photos and screenshots from your devices are saved in seconds")).font(.system(size: 12.5)).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading)
                    }.toggleStyle(.switch)
                    HStack {
                        Button(L("오늘 사진 모두", "All from today")) { ph.bring(["today"]) }.buttonStyle(Solid()); Button(L("최근 20장", "Latest 20")) { ph.bring(["recent", "20"]) }.buttonStyle(Soft())
                        if ph.working { ProgressView().controlSize(.small) }; Text(ph.result).font(.system(size: 13)).foregroundStyle(.secondary)
                    }.disabled(ph.working)
                }
            }
            if !ph.recent.isEmpty {
                Text(L("최근 가져온 사진", "Recently imported")).font(.system(size: 14, weight: .semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                    ForEach(ph.recent, id: \.self) { u in
                        Button { NSWorkspace.shared.open(u) } label: { Thumb(url: u) }.buttonStyle(.plain).onDrag { NSItemProvider(contentsOf: u) ?? NSItemProvider() }.help(u.lastPathComponent)
                    }
                }
            }
            Text(L("폰으로 보내려면 기기 화면의 [파일 보내기]를 쓰거나, 폰 화면 창에 파일을 끌어다 놓으세요.", "To send files, use Send files on the device page or drop them onto the phone window.")).font(.system(size: 12)).foregroundStyle(.secondary)
        }.onAppear { ph.reload() }
    }
}
struct Thumb: View {
    let url: URL
    @State private var img: CGImage?
    var body: some View {
        Color.panel.aspectRatio(1, contentMode: .fit).overlay { if let img { Image(decorative: img, scale: 1).resizable().scaledToFill() } }.clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .task(id: url) {
                let u = url
                img = await Task.detached { CGImageSourceCreateWithURL(u as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 260, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) } }.value
            }
    }
}

// MARK: 설정
struct SettingsView: View {
    @AppStorage("keepWireless") var keep = true
    @AppStorage("onTop") var onTop = true
    @AppStorage("screenOff") var off = false
    @AppStorage("macName") private var macName = ""
    @ObservedObject private var lang = Lang.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Header(title: L("설정", "Settings"), sub: L("버전 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")", "Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")) { EmptyView() }
            AccountPanel()
            Panel { NameField(label: L("이 맥의 이름 · 폰에서 이렇게 보여요", "This Mac's name, as phones see it"), value: macName.isEmpty ? MAC_NAME : macName) { macName = String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)); Presenter.shared.sendInfo() } }
            Panel {
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text(L("언어", "Language")).font(.system(size: 14, weight: .semibold)); Text(L("폰의 BAEKCo 앱에도 함께 적용돼요", "Also applies to the BAEKCo app on your phone")).font(.system(size: 12)).foregroundStyle(.secondary) }
                    Spacer()
                    Picker("", selection: $lang.pick) { Text(L("맥 설정 따르기", "Same as Mac")).tag(""); Text("한국어").tag("ko"); Text("English").tag("en") }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            Panel {
                VStack(spacing: 16) {
                    row(L("케이블 없이도 계속 연결", "Stay connected without the cable"), L("내 기기는 같은 Wi-Fi나 핫스팟에서 무선으로 이어져요", "Your devices stay linked over the same Wi-Fi or hotspot"), $keep)
                    Divider(); row(L("폰 화면 창을 항상 위에", "Keep the phone window on top"), L("다른 창에 가려지지 않아요", "Other windows will not cover it"), $onTop)
                    Divider(); row(L("맥에서 보는 동안 폰 화면 끄기", "Turn off the phone screen while viewing"), L("배터리를 아끼고 옆 사람에게 보이지 않아요", "Saves battery and keeps it private"), $off)
                }
            }.onChange(of: onTop) { _ in DeviceManager.shared.restartMirrors() }.onChange(of: off) { _ in DeviceManager.shared.restartMirrors() }
            HStack { Button(L("진단 기록 열기", "Open log")) { NSWorkspace.shared.open(LOGFILE) }.buttonStyle(Soft()) }
            HStack(spacing: 14) {
                Tiger(outline: true).frame(width: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("BAEKCo").font(.system(size: 15, weight: .heavy)); Text(L("BAEKCODE가 만든 연결 앱", "Connect · Companion by BAEKCODE")).font(.system(size: 12.5))
                    Text(CREDIT).font(.system(size: 11.5)).foregroundStyle(.secondary); Text("Powered by scrcpy · Android Platform Tools · xterm.js").font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
            }.padding(.top, 8)
        }
    }
    private func row(_ t: String, _ s: String, _ b: Binding<Bool>) -> some View {
        Toggle(isOn: b) { VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 14, weight: .semibold)); Text(s).font(.system(size: 12)).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch)
    }
}
