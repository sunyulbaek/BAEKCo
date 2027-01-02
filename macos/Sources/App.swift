// BAEKCo — 모바일 기기를 맥에 잇는 앱
// © 2027 BAEKCODE (백코드) · Developed by Sunyul Baek
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var duplicate = false
    func applicationDidFinishLaunching(_ n: Notification) {
        if ProcessInfo.processInfo.environment["BAEKCO_GAME"] != nil { NSApp.setActivationPolicy(.prohibited); DispatchQueue.main.async { NSApp.windows.forEach { $0.orderOut(nil) } } }      // 시험용 복사본은 창을 띄우지 않는다
        signal(SIGPIPE, SIG_IGN)
        let me = NSRunningApplication.current
        if let o = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").first(where: { $0.processIdentifier != me.processIdentifier && !$0.isTerminated }) {
            duplicate = true; o.activate(); NSApp.terminate(nil); return
        }
        DeviceManager.shared.start(); Photos.shared.start()
        if UserDefaults.standard.bool(forKey: "serverOn") { Presenter.shared.set(true) }
        Presenter.shared.startPads(); Sticks.shared.start(); Keyboards.shared.start(); Account.shared.start()
    }
    func application(_ a: NSApplication, open urls: [URL]) { urls.forEach(Account.shared.back) }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }   // 메뉴 막대에서 계속 동작
    func applicationWillTerminate(_ n: Notification) {
        if duplicate { return }
        SideDisplay.shared.turnOff(); Presenter.shared.quit(); DeviceManager.shared.stop()
    }
}

@main struct BAEKCoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var dm = DeviceManager.shared
    @StateObject private var pr = Presenter.shared
    @StateObject private var side = SideDisplay.shared
    @StateObject private var ph = Photos.shared
    var body: some Scene {
        Window(APP, id: "main") { RootView().environmentObject(dm).environmentObject(pr).environmentObject(side).environmentObject(ph) }
            .windowStyle(.hiddenTitleBar).defaultSize(width: 920, height: 640)
        MenuBarExtra {
            MenuContent(dm: dm, pr: pr, side: side)
        } label: { Image(nsImage: menuBarTiger(active: dm.devices.contains(where: \.online))).accessibilityLabel(APP) }
    }
}
struct MenuContent: View {
    @ObservedObject var dm: DeviceManager
    @ObservedObject var pr: Presenter
    @ObservedObject var side: SideDisplay
    @ObservedObject private var lang = Lang.shared
    @ObservedObject private var hub = PadHub.shared
    @ObservedObject private var sticks = Sticks.shared
    @ObservedObject private var keys = Keyboards.shared
    @ObservedObject private var sv = Servers.shared
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        if !dm.devices.contains(where: \.online) { Text(L("연결된 기기 없음", "No device connected")) }
        ForEach(dm.devices.filter(\.online)) { d in
            Toggle(L("\(d.name) 화면 보기", "View \(d.name)"), isOn: Binding(get: { dm.mirroring.contains(d.id) || dm.starting.contains(d.id) }, set: { dm.setMirror(d, $0) }))
        }
        Button(dm.searching ? L("찾는 중", "Searching") : L("기기 찾기", "Find devices")) { dm.search() }.disabled(dm.searching)
        Divider()
        Toggle(L("발표 대본", "Presentation script"), isOn: Binding(get: { pr.isOn }, set: { pr.set($0) }))
        Toggle(L("폰 조이스틱", "Phone controllers"), isOn: Binding(get: { pr.padsOn }, set: { pr.setPads($0) }))
        if hub.pads.count + sticks.ready + keys.saved.count > 0 { Text(L("준비된 기기 \(hub.pads.count + sticks.ready + keys.saved.count)대", "\(hub.pads.count + sticks.ready + keys.saved.count) ready")) }
        Toggle(L("보조 모니터", "Second display"), isOn: Binding(get: { side.isOn }, set: { side.set($0); if $0 { pr.set(true) } }))
        if !sv.shown.isEmpty { Menu(L("서버", "Servers")) { ForEach(sv.shown) { s in Button(s.title) { sv.show(s); openWindow(id: "main"); DispatchQueue.main.async { NotificationCenter.default.post(name: .init("openTab"), object: "servers") }; NSApp.activate(ignoringOtherApps: true) } } } }
        Divider()
        Button(L("BAEKCo 열기", "Open BAEKCo")) { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
        Button(L("종료", "Quit")) { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
