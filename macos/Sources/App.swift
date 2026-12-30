// BAEKCo — 모바일 기기를 맥에 잇는 앱
// © 2027 BAEKCODE (백코드) · Developed by Sunyul Baek
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var duplicate = false
    func applicationDidFinishLaunching(_ n: Notification) {
        signal(SIGPIPE, SIG_IGN)
        let me = NSRunningApplication.current
        if let o = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").first(where: { $0.processIdentifier != me.processIdentifier && !$0.isTerminated }) {
            duplicate = true; o.activate(); NSApp.terminate(nil); return
        }
        DeviceManager.shared.start(); Photos.shared.start()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }   // 메뉴 막대에서 계속 동작
    func applicationWillTerminate(_ n: Notification) {
        if duplicate { return }
        SideDisplay.shared.turnOff(); Presenter.shared.set(false); DeviceManager.shared.stop()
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
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        if !dm.devices.contains(where: \.online) { Text("연결된 기기 없음") }
        ForEach(dm.devices.filter(\.online)) { d in
            Toggle("\(d.name) 화면 보기", isOn: Binding(get: { dm.mirroring.contains(d.id) || dm.starting.contains(d.id) }, set: { dm.setMirror(d, $0) }))
        }
        Button(dm.searching ? "찾는 중" : "기기 찾기") { dm.search() }.disabled(dm.searching)
        Divider()
        Toggle("대본 화면", isOn: Binding(get: { pr.isOn }, set: { pr.set($0) }))
        Toggle("보조 모니터", isOn: Binding(get: { side.isOn }, set: { side.set($0); if $0 { pr.set(true) } }))
        Divider()
        Button("BAEKCo 열기") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
        Button("종료") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
