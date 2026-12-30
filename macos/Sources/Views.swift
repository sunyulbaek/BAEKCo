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
    static let panel = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.965, alpha: 1) })
    static let page = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 0.085, alpha: 1) : .white })
}
struct Solid: ButtonStyle {
    var wide = false
    @Environment(\.isEnabled) var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 16).frame(height: 34).frame(maxWidth: wide ? .infinity : nil)
            .foregroundStyle(Color.page).background(Color.primary.opacity(c.isPressed ? 0.7 : on ? 1 : 0.3), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).contentShape(Rectangle())
    }
}
struct Soft: ButtonStyle {
    var wide = false
    @Environment(\.isEnabled) var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 34).frame(maxWidth: wide ? .infinity : nil)
            .foregroundStyle(Color.primary.opacity(on ? 1 : 0.4)).background(Color.primary.opacity(c.isPressed ? 0.16 : 0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).contentShape(Rectangle())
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

enum Tab: String, CaseIterable { case devices = "기기", present = "발표", photos = "사진", settings = "설정"
    var icon: String { switch self { case .devices: "iphone.gen3"; case .present: "text.quote"; case .photos: "photo.on.rectangle"; case .settings: "gearshape" } }
}

struct RootView: View {
    @State private var tab = Tab(rawValue: UserDefaults.standard.string(forKey: "openTab") ?? "") ?? .devices
    @EnvironmentObject var dm: DeviceManager
    @EnvironmentObject var pr: Presenter
    @EnvironmentObject var side: SideDisplay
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
                    Button { tab = t } label: {
                        HStack(spacing: 10) {
                            Image(systemName: t.icon).font(.system(size: 14)).frame(width: 20)
                            Text(t.rawValue).font(.system(size: 14, weight: tab == t ? .semibold : .regular)); Spacer()
                            if t == .devices && online > 0 { Text("\(online)").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary) }
                            if t == .present && (pr.isOn || side.isOn) { Circle().fill(.green).frame(width: 7, height: 7) }
                        }
                        .padding(.horizontal, 10).frame(height: 36).contentShape(Rectangle())
                        .background(tab == t ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }.buttonStyle(.plain).accessibilityAddTraits(tab == t ? .isSelected : [])
                }
                Spacer()
                Text("BAEKCODE").font(.system(size: 10, weight: .heavy)).tracking(1.6).foregroundStyle(.secondary).padding(.leading, 8)
            }
            .padding(.top, 44).padding([.horizontal, .bottom], 14).frame(width: 196).background(Color.panel)
            ScrollView {
                Group {
                    switch tab { case .devices: DevicesView(); case .present: PresentView(); case .photos: PhotosView(); case .settings: SettingsView() }
                }.padding(.horizontal, 32).padding(.top, 44).padding(.bottom, 28).frame(maxWidth: 900, alignment: .topLeading).frame(maxWidth: .infinity)
            }.background(Color.page)
        }
        .ignoresSafeArea().frame(minWidth: 820, minHeight: 560)
    }
}

// MARK: 기기
struct DevicesView: View {
    @EnvironmentObject var dm: DeviceManager
    @State private var adding = false
    var sub: String {
        if dm.searching { return "이 Wi-Fi에서 기기를 찾고 있어요" }
        let n = dm.devices.filter(\.online).count
        return n == 0 ? "연결된 기기가 없어요" : "\(n)대 연결됨"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Header(title: "내 기기", sub: sub) {
                HStack {
                    Button { dm.search() } label: { Label(dm.searching ? "찾는 중" : "기기 찾기", systemImage: "arrow.clockwise") }.buttonStyle(Soft()).disabled(dm.searching)
                    Button { adding = true } label: { Label("기기 추가", systemImage: "plus") }.buttonStyle(Solid())
                }
            }
            if dm.toolsMissing { ToolsMissing() }
            if dm.needsAllow { Note(icon: "hand.tap.fill", text: "폰 화면에 뜬 [USB 디버깅을 허용하시겠습니까?]에서 [항상 허용]을 체크하고 [허용]을 눌러 주세요.", color: .blue) }
            if dm.blocked {
                Note(icon: "lock.fill", text: "폰은 찾았는데 맥이 막고 있어요. 시스템 설정 → 개인정보 보호 및 보안 → 로컬 네트워크에서 BAEKCo를 켜 주세요.")
                Button("로컬 네트워크 설정 열기") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!) }.buttonStyle(Soft())
            }
            if let m = dm.message { Note(icon: "info.circle.fill", text: m) }
            if dm.devices.isEmpty { Empty(adding: $adding) } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 264, maximum: 330), spacing: 20, alignment: .top)], alignment: .leading, spacing: 24) {
                    ForEach(dm.devices) { DeviceCard(d: $0) }
                }
            }
        }.sheet(isPresented: $adding) { AddSheet() }
    }
}
struct ToolsMissing: View {
    let cmd = "brew install scrcpy && brew install --cask android-platform-tools"
    var body: some View {
        Note(icon: "wrench.fill", text: "처음 한 번 설치가 필요해요. 아래 명령을 터미널에 붙여넣은 뒤 앱을 다시 열어 주세요.")
        HStack { Text(cmd).font(.system(size: 12, design: .monospaced)).textSelection(.enabled); Button("복사") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(cmd, forType: .string) }.buttonStyle(Soft()) }
    }
}
struct Empty: View {
    @Binding var adding: Bool
    @EnvironmentObject var dm: DeviceManager
    var body: some View {
        VStack(spacing: 14) {
            Tiger(mood: dm.searching ? .searching : .asleep, outline: true).frame(width: 120, height: 120)
            Text("갤럭시를 케이블로 꽂아 보세요").font(.system(size: 19, weight: .bold))
            Text("Wi-Fi가 없어도 바로 연결돼요. 한 번 연결한 기기는 기억해요.").foregroundStyle(.secondary)
            Button("연결 방법 보기") { adding = true }.buttonStyle(Solid())
        }.frame(maxWidth: .infinity).padding(.vertical, 56)
    }
}
struct DeviceCard: View {
    let d: Device
    @EnvironmentObject var dm: DeviceManager
    @EnvironmentObject var pr: Presenter
    var body: some View {
        let s = CardStyle.all[d.color % CardStyle.all.count], ink: Color = s.dark ? .white : .black
        let on = dm.mirroring.contains(d.id), wait = dm.starting.contains(d.id)
        VStack(spacing: 12) {
            VStack(alignment: .leading) {
                HStack(alignment: .top) {
                    Tiger(mood: wait ? .searching : d.online ? .awake : .asleep, outline: !s.dark).frame(width: 46, height: 46)
                    Spacer()
                    HStack(spacing: 5) {
                        Circle().fill(d.online ? Color.green : ink.opacity(0.35)).frame(width: 7, height: 7)
                        Text(d.link?.rawValue ?? "연결 안 됨").font(.system(size: 12, weight: .semibold))
                    }.padding(.horizontal, 9).padding(.vertical, 5).background(ink.opacity(0.13), in: Capsule())
                }
                Spacer()
                Text(d.name).font(.system(size: 19, weight: .bold)).tracking(-0.3).lineLimit(1)
                HStack {
                    Text(d.model).font(.system(size: 12)).opacity(0.7); Spacer()
                    if let b = d.battery { Label("\(b)%", systemImage: b > 60 ? "battery.100" : b > 25 ? "battery.50" : "battery.25").font(.system(size: 12, weight: .medium)).opacity(0.85) }
                }
            }
            .foregroundStyle(ink).padding(17).frame(height: 168)
            .background(LinearGradient(colors: [s.a, s.b], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            .shadow(color: .black.opacity(d.online ? 0.16 : 0), radius: 10, y: 5).opacity(d.online ? 1 : 0.55)
            .onTapGesture { if on { dm.focus(d) } else if d.online { dm.setMirror(d, true) } }
            HStack(spacing: 10) {
                Toggle(isOn: Binding(get: { on || wait }, set: { dm.setMirror(d, $0) })) { Text(wait ? "여는 중" : "화면 보기").font(.system(size: 13, weight: .medium)) }.toggleStyle(.switch).disabled(!d.online)
                Spacer()
                Button { sendScript() } label: { Label("대본", systemImage: "text.quote") }.buttonStyle(Soft()).disabled(!d.online).help("이 폰에 발표 대본을 바로 띄워요")
                Menu {
                    if on { Button("화면 앞으로 가져오기") { dm.focus(d) } }
                    Button("카드 색 바꾸기") { dm.recolor(d) }
                    Divider(); Button("이 기기 지우기", role: .destructive) { dm.forget(d) }
                } label: { Image(systemName: "ellipsis").frame(width: 24, height: 24) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("더 보기")
            }.padding(.horizontal, 4)
        }
    }
    private func sendScript() {
        if pr.isOn { pr.open(on: d) } else { pr.set(true); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { pr.open(on: d) } }
    }
}

struct AddSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var dm: DeviceManager
    @State private var way = 0
    @State private var more = false
    @State private var ip = ""
    @State private var code = ""
    @State private var busy = false
    @State private var note = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { Tiger(outline: true).frame(width: 34); Text("기기 추가").font(.system(size: 21, weight: .bold)); Spacer(); Button("닫기") { dismiss() }.buttonStyle(Soft()).keyboardShortcut(.cancelAction) }
            Picker("", selection: $way) { Text("케이블").tag(0); Text("폰 핫스팟").tag(1); Text("같은 Wi-Fi").tag(2); Text("아이폰·아이패드").tag(3) }.pickerStyle(.segmented).labelsHidden()
            VStack(alignment: .leading, spacing: 14) {
                switch way {
                case 0:
                    step(1, "갤럭시: 설정 → 휴대전화 정보 → 소프트웨어 정보 → [빌드번호]를 7번 누르기")
                    step(2, "설정 → 개발자 옵션 → [USB 디버깅] 켜기")
                    step(3, "케이블로 맥에 꽂고, 폰에 뜬 창에서 [항상 허용] → [허용]")
                    Text("Wi-Fi가 전혀 없어도 되고 화면도 가장 빨라요. 1, 2번은 처음 한 번만 하면 돼요.").foregroundStyle(.secondary)
                case 1:
                    step(1, "처음 한 번은 케이블로 연결하기")
                    step(2, "갤럭시에서 [모바일 핫스팟] 켜기")
                    step(3, "맥의 Wi-Fi에서 그 핫스팟 고르기 → 자동으로 연결돼요")
                    Text("공유기도 케이블도 필요 없어요. 핫스팟을 쓰는 동안 맥 인터넷은 폰 데이터를 써요. 폰을 껐다 켰으면 케이블을 한 번 다시 꽂아 주세요.").foregroundStyle(.secondary)
                case 2:
                    step(1, "맥과 폰을 같은 Wi-Fi에 연결하기")
                    step(2, "[기기 찾기] 누르기")
                    Button { dm.search(); dismiss() } label: { Label("기기 찾기", systemImage: "arrow.clockwise") }.buttonStyle(Solid())
                    DisclosureGroup("주소를 직접 입력하기", isExpanded: $more) {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack { TextField("IP 주소 (무선 페어링이면 IP:포트)", text: $ip); TextField("페어링 코드 6자리 (없으면 비워두기)", text: $code) }.textFieldStyle(.roundedBorder)
                            HStack { Button(busy ? "연결 중" : "연결") { manual() }.buttonStyle(Soft()).disabled(ip.isEmpty || busy); Text(note).foregroundStyle(.secondary) }
                            Text("Tailscale을 맥과 폰에 모두 깔았다면 폰의 100.x.x.x 주소를 넣으세요. Wi-Fi가 서로 달라도 연결돼요.").foregroundStyle(.secondary)
                        }.padding(.top, 8)
                    }
                    Text("학교·회사·카페 Wi-Fi는 기기끼리 연결을 막기도 해요. 그럴 땐 케이블이나 폰 핫스팟을 쓰세요.").foregroundStyle(.secondary)
                default:
                    step(1, "왼쪽 [발표]에서 대본 화면 켜기")
                    step(2, "아이폰·아이패드 카메라로 QR 찍기")
                    Text("앱을 깔지 않아도 대본과 보조 모니터를 볼 수 있어요. 맥과 같은 Wi-Fi이거나 맥이 아이폰 핫스팟에 연결돼 있어야 해요. 아이폰 화면 미러링은 Apple 정책상 지원하지 않아요.").foregroundStyle(.secondary)
                }
            }.font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.padding(24).frame(width: 540, height: 400)
    }
    private func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) { Text("\(n)").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.page).frame(width: 21, height: 21).background(Color.primary, in: Circle()); Text(t) }
    }
    private func manual() {
        busy = true; note = ""
        let end: (Bool) -> Void = { ok in busy = false; note = ok ? "연결됐어요" : "연결하지 못했어요. 주소를 확인해 주세요."; if ok { dismiss() } }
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
    @State private var pick = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Header(title: "발표", sub: "맥에는 슬라이드, 폰·태블릿에는 대본") { EmptyView() }
            Panel {
                VStack(alignment: .leading, spacing: 16) {
                    Toggle(isOn: Binding(get: { pr.isOn }, set: { pr.set($0) })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("대본 화면").font(.system(size: 17, weight: .bold))
                            Text(pr.isOn ? (pr.viewers == 0 ? "켜짐 · 아직 보고 있는 기기가 없어요" : "켜짐 · \(pr.viewers)대에서 보는 중") : "슬라이드를 넘기면 대본도 같이 넘어가요").font(.system(size: 12.5)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.toggleStyle(.switch)
                    Picker("대본 가져올 곳", selection: $pr.source) { ForEach(ScriptSource.allCases.filter(\.installed)) { Text($0.label).tag($0) } }.pickerStyle(.segmented).frame(maxWidth: 440)
                    if pr.source == .text {
                        TextEditor(text: $pr.text).font(.system(size: 13)).frame(height: 120).scrollContentBackground(.hidden).padding(8).background(Color.page, in: RoundedRectangle(cornerRadius: 10))
                        Text("슬라이드 사이에 --- 한 줄을 넣으세요. Google Slides처럼 자동으로 읽을 수 없는 발표에 쓰고, 폰의 [다음] 버튼으로 대본만 넘겨요.").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    if pr.isOn { Divider(); live }
                }
            }
            Panel {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: Binding(get: { side.isOn }, set: { side.set($0); if $0 { pr.set(true) } })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("보조 모니터").font(.system(size: 17, weight: .bold))
                            Text(side.isOn ? "켜짐 · 마우스를 맥 화면 밖으로 넘기면 보조 모니터로 가요" : "폰·태블릿을 맥의 두 번째 화면으로 써요. 끄면 바로 원래대로 돌아와요").font(.system(size: 12.5)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.toggleStyle(.switch)
                    if side.needsPermission {
                        Note(icon: "lock.fill", text: "처음 한 번 허용이 필요해요. [설정 열기]를 눌러 목록에서 BAEKCo를 켜고, [앱 다시 열기]를 눌러 주세요.", color: .blue)
                        HStack {
                            Button("설정 열기") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }.buttonStyle(Solid())
                            Button("앱 다시 열기") { relaunchApp() }.buttonStyle(Soft())
                        }
                    }
                    if let e = side.error { Note(icon: "exclamationmark.triangle.fill", text: e) }
                    HStack {
                        Picker("크기", selection: $side.size) { ForEach(DisplaySize.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented).frame(width: 230)
                        Spacer()
                        if side.isOn { Button("디스플레이 배치") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension")!) }.buttonStyle(Soft()) }
                    }
                    if side.isOn {
                        ForEach(dm.devices.filter(\.online)) { d in Button { pr.open(on: d, screen: true) } label: { Label("\(d.name)에 보조 모니터 띄우기", systemImage: "rectangle.on.rectangle") }.buttonStyle(Solid()) }
                        Note(icon: "arrow.left.arrow.right", text: "PowerPoint 슬라이드가 폰 쪽에 나오면, 맥의 발표자 화면 위쪽 [디스플레이 바꾸기(Swap Displays)]를 누르세요. 대본만 필요하면 보조 모니터 없이 대본 화면만 켜는 게 더 편해요.", color: .blue)
                        Text("다른 기기는 위 QR로 연 뒤 오른쪽 위 ▣ 버튼을 누르세요.").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
            }
        }.onAppear { pr.refreshURLs() }.onReceive(dm.$network) { _ in pr.refreshURLs() }
    }
    @ViewBuilder var live: some View {
        let url = pr.urls.indices.contains(pick) ? pr.urls[pick] : pr.urls.first ?? ""
        HStack(alignment: .top, spacing: 22) {
            VStack(spacing: 8) {
                if url.isEmpty { Text("네트워크 없음").font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 156, height: 156) }
                else { Image(nsImage: qr(url)).interpolation(.none).resizable().frame(width: 156, height: 156).padding(8).background(.white, in: RoundedRectangle(cornerRadius: 12)).accessibilityLabel("대본 화면 QR 코드") }
                Text("카메라로 찍으면 바로 열려요").font(.system(size: 12)).foregroundStyle(.secondary)
                if pr.urls.count > 1 { Picker("", selection: $pick) { ForEach(pr.urls.indices, id: \.self) { Text(URL(string: pr.urls[$0])?.host ?? "").tag($0) } }.labelsHidden().frame(width: 160) }
                Button("주소 복사") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url, forType: .string) }.buttonStyle(Soft()).disabled(url.isEmpty)
            }
            VStack(alignment: .leading, spacing: 12) {
                ForEach(dm.devices.filter(\.online)) { d in
                    Button { pr.open(on: d) } label: { Label("\(d.name)에 바로 띄우기", systemImage: "iphone.gen3.radiowaves.left.and.right") }.buttonStyle(Solid())
                }
                ScriptPreview(s: pr.slide)
            }.frame(maxWidth: .infinity, alignment: .leading)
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
                Text(s.notes.isEmpty ? "이 장에는 대본이 없어요" : s.notes).font(.system(size: 14)).lineLimit(7).foregroundStyle(s.notes.isEmpty ? .secondary : .primary)
                if !s.live { Text("미리보기예요. 슬라이드 쇼를 시작하면 시간이 재지고 폰에서 넘길 수 있어요.").font(.system(size: 12)).foregroundStyle(.secondary) }
            case "denied":
                Text("발표 앱을 읽으려면 허용이 필요해요").font(.system(size: 14, weight: .semibold))
                Button("자동화 설정 열기") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) }.buttonStyle(Soft())
            case "none": Text("열려 있는 발표 파일이 없어요").foregroundStyle(.secondary)
            default: Text("발표 앱에서 파일을 열면 대본이 나와요").foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading).padding(14).background(Color.page, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: 사진
struct PhotosView: View {
    @EnvironmentObject var ph: Photos
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Header(title: "사진", sub: "폰에서 찍거나 카톡으로 받은 사진을 맥으로") { Button("폴더 열기") { ph.openFolder() }.buttonStyle(Soft()) }
            Panel {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: $ph.auto) {
                        VStack(alignment: .leading, spacing: 3) { Text("자동으로 가져오기").font(.system(size: 17, weight: .bold)); Text("새 사진·스크린샷·카톡 사진이 몇 초 안에 맥에 저장돼요").font(.system(size: 12.5)).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading)
                    }.toggleStyle(.switch)
                    HStack {
                        Button("오늘 사진 모두") { ph.bring(["today"]) }.buttonStyle(Solid()); Button("최근 20장") { ph.bring(["recent", "20"]) }.buttonStyle(Soft())
                        if ph.working { ProgressView().controlSize(.small) }; Text(ph.result).font(.system(size: 13)).foregroundStyle(.secondary)
                    }.disabled(ph.working)
                }
            }
            if !ph.recent.isEmpty {
                Text("최근 가져온 사진").font(.system(size: 14, weight: .semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                    ForEach(ph.recent, id: \.self) { u in
                        Button { NSWorkspace.shared.open(u) } label: { Thumb(url: u) }.buttonStyle(.plain).onDrag { NSItemProvider(contentsOf: u) ?? NSItemProvider() }.help(u.lastPathComponent)
                    }
                }
            }
            Text("맥에서 폰으로 보낼 때는 파일을 폰 화면 창에 끌어다 놓으세요. 폰의 Download 폴더에 저장돼요.").font(.system(size: 12)).foregroundStyle(.secondary)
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
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Header(title: "설정", sub: "버전 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")") { EmptyView() }
            Panel {
                VStack(spacing: 16) {
                    row("케이블을 뽑아도 계속 연결", "같은 Wi-Fi나 폰 핫스팟에서 무선으로 이어져요", $keep)
                    Divider(); row("폰 화면 창을 항상 위에", "다른 창에 가려지지 않아요", $onTop)
                    Divider(); row("미러링 중 폰 화면 끄기", "배터리를 아끼고 옆 사람에게 안 보여요", $off)
                }
            }.onChange(of: onTop) { _ in DeviceManager.shared.restartMirrors() }.onChange(of: off) { _ in DeviceManager.shared.restartMirrors() }
            HStack { Button("로그 보기") { NSWorkspace.shared.open(LOGFILE) }.buttonStyle(Soft()) }
            HStack(spacing: 14) {
                Tiger(outline: true).frame(width: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("BAEKCo").font(.system(size: 15, weight: .heavy)); Text("BAEKCODE의 Connect · Companion").font(.system(size: 12.5))
                    Text(CREDIT).font(.system(size: 11.5)).foregroundStyle(.secondary); Text("Powered by scrcpy · Android Platform Tools").font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
            }.padding(.top, 8)
        }
    }
    private func row(_ t: String, _ s: String, _ b: Binding<Bool>) -> some View {
        Toggle(isOn: b) { VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 14, weight: .semibold)); Text(s).font(.system(size: 12)).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch)
    }
}
