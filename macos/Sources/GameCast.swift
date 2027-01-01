// 게임 화면을 조이스틱 폰으로. 게임 창에서 그 폰의 자리(몇 P)가 보는 부분만 GPU 가 잘라 주고, 하드웨어로 압축해 보낸다.
// 같은 부분을 보는 폰끼리는 영상 한 줄기를 나눠 쓴다. 보는 폰이 없으면 아무것도 찍지 않는다.
import AppKit
import ScreenCaptureKit

final class GameCast {
    static let shared = GameCast()
    private static let apps = [ProcessInfo.processInfo.environment["BAEKCO_GAME"] ?? "com.baekcode.baekgame.play"]      // 환경 변수는 시험용
    // 아래는 모두 메인에서
    private var wanted = Set<ObjectIdentifier>(), casts: [String: Cast] = [:], told: [ObjectIdentifier: String] = [:]
    private var spare: [String: Double] = [:]            // 아무도 안 보게 된 줄기와 그때. 잠깐 두었다가 멈춘다(다시 켜거나 배치가 바뀌어도 바로 나오게)
    private static let linger = 4.0
    private var timer: Timer?, window: SCWindow?, asking = false
    private var server: Server { Presenter.shared.server }

    func want(_ id: ObjectIdentifier, _ on: Bool) {
        DispatchQueue.main.async {
            if on { self.wanted.insert(id) } else { self.wanted.remove(id) }
            self.told[id] = nil
            if self.timer == nil, !self.wanted.isEmpty { self.timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.look() } }
            self.look()
        }
    }
    func refresh() { DispatchQueue.main.async { if !self.wanted.isEmpty { self.look() } } }
    private func look() { PadHub.shared.views { v in self.arrange(v) } }

    private func arrange(_ v: PadHub.View) {
        if wanted.isEmpty {
            trim([])
            if casts.isEmpty { timer?.invalidate(); timer = nil; window = nil }
            return
        }
        guard CGPreflightScreenCaptureAccess() else { stopAll(); wanted.forEach { tell($0, "permission") }; return }
        guard let (id, frame, scale, full) = Self.find() else { stopAll(); window = nil; wanted.forEach { tell($0, "none") }; return }
        guard let win = window, win.windowID == id else {
            guard !asking else { return }
            asking = true; stopAll()
            SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { c, _ in
                DispatchQueue.main.async { self.asking = false; self.window = c?.windows.first { $0.windowID == id }; if self.window != nil { self.look() } }
            }
            return
        }
        // 제목 막대를 뺀 게임 그림의 자리(창 안쪽, 왼쪽 위가 0)
        let bar = full ? 0 : NSWindow.frameRect(forContentRect: .init(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled, .closable, .miniaturizable, .resizable]).height - 300
        var pic = CGRect(x: 0, y: bar, width: frame.width, height: frame.height - bar)
        if let a = v.aspect {
            let w = min(pic.width, pic.height * a), h = w / a
            pic = CGRect(x: pic.midX - w / 2, y: pic.midY - h / 2, width: w, height: h)
        }
        server.clients { all in
            // (폰, 조이스틱 id)
            var use = Set<String>()
            for id in self.wanted {
                guard let pad = all[id] else { continue }
                let r = pad.flatMap { v.seats[$0] }.flatMap { v.rects[$0] } ?? CGRect(x: 0, y: 0, width: 1, height: 1)
                let src = CGRect(x: pic.minX + r.minX * pic.width, y: pic.minY + r.minY * pic.height, width: r.width * pic.width, height: r.height * pic.height).integral
                let k = String(format: "%.3f %.3f %.3f %.3f", r.minX, r.minY, r.width, r.height); use.insert(k)
                let c = self.casts[k] ?? Cast(self.server.queue); self.casts[k] = c
                c.show(win, src, scale); self.server.watch(id, c.pipe, c.stills); self.tell(id, "on")
            }
            self.trim(use)
        }
    }
    private func trim(_ use: Set<String>) {
        let now = CFAbsoluteTimeGetCurrent()
        for (k, c) in casts {
            if use.contains(k) { spare[k] = nil } else if let t = spare[k] { if now - t > Self.linger { c.stop(); casts[k] = nil; spare[k] = nil } } else { spare[k] = now }
        }
    }
    private func tell(_ id: ObjectIdentifier, _ s: String) { if told[id] != s { told[id] = s; server.tell(id, ["t": "view", "state": s]) } }
    private func stopAll() { casts.values.forEach { $0.stop() }; casts = [:]; spare = [:]; for id in wanted { server.watch(id, nil, nil) } }

    /// 게임 창: 번호, 크기, 화면 배율, 전체 화면인지
    private static func find() -> (CGWindowID, CGRect, CGFloat, Bool)? {
        var pids = Set(NSWorkspace.shared.runningApplications.filter { apps.contains($0.bundleIdentifier ?? "") }.map(\.processIdentifier))
        // 게임이 여러 개 떠 있으면 BAEKGAME 이 직접 띄운 것만
        if pids.count > 1 {
            let hubs = Set(NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == "com.baekcode.baekgame" }.map(\.processIdentifier))
            let own = pids.filter { p in var i = proc_bsdinfo(); return proc_pidinfo(p, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 && hubs.contains(Int32(bitPattern: i.pbi_ppid)) }
            if !own.isEmpty { pids = own }
        }
        guard !pids.isEmpty, let l = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] else { return nil }
        let all: [(CGWindowID, CGRect, Bool)] = l.compactMap { w in
            guard let p = w[kCGWindowOwnerPID] as? Int32, pids.contains(p), w[kCGWindowLayer] as? Int == 0 || w[kCGWindowIsOnscreen] as? Bool == true, let n = w[kCGWindowNumber] as? CGWindowID,
                  let b = (w[kCGWindowBounds] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }), b.width > 300, b.height > 200 else { return nil }
            return (n, b, w[kCGWindowIsOnscreen] as? Bool == true)
        }
        guard let w = all.max(by: { ($0.2 ? 1 : 0, $0.1.width * $0.1.height) < ($1.2 ? 1 : 0, $1.1.width * $1.1.height) }) else { return nil }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let s = NSScreen.screens.max { a, b in area(a, w.1, top) < area(b, w.1, top) }
        let full = s.map { abs($0.frame.width - w.1.width) < 2 && w.1.height > $0.frame.height - 60 } ?? false
        return (w.0, w.1, s?.backingScaleFactor ?? 2, full)
    }
    private static func area(_ s: NSScreen, _ r: CGRect, _ top: CGFloat) -> CGFloat {
        let i = CGRect(x: s.frame.minX, y: top - s.frame.maxY, width: s.frame.width, height: s.frame.height).intersection(r); return i.isNull ? 0 : i.width * i.height
    }
}

/// 게임 창의 한 부분을 찍는 줄기
private final class Cast: NSObject, SCStreamOutput, SCStreamDelegate {
    let pipe: VideoPipe, stills: StillPipe              // 폰 앱, 웹
    private let q: DispatchQueue, frames = DispatchQueue(label: "game frames", qos: .userInteractive)
    private var stream: SCStream?, src = CGRect.zero, id: CGWindowID = 0
    init(_ q: DispatchQueue) { self.q = q; pipe = VideoPipe(q, game: true); stills = StillPipe(q) }
    private func config(_ r: CGRect, _ scale: CGFloat) -> SCStreamConfiguration {
        let c = SCStreamConfiguration(), k = min(1, 1280 / (r.width * scale), 720 / (r.height * scale)) * scale      // 폰에서 보일 만큼만
        c.sourceRect = r; c.width = max(64, Int(r.width * k) / 2 * 2); c.height = max(64, Int(r.height * k) / 2 * 2); c.scalesToFit = true
        c.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange; c.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        c.showsCursor = false; c.ignoreShadowsSingleWindow = true; c.minimumFrameInterval = CMTime(value: 1, timescale: 60); c.queueDepth = 5
        return c
    }
    func show(_ w: SCWindow, _ r: CGRect, _ scale: CGFloat) {
        guard r.width > 20, r.height > 20 else { return }
        if stream != nil, id == w.windowID { if r != src { src = r; stream?.updateConfiguration(config(r, scale)) { _ in } }; return }
        stop(); src = r; id = w.windowID
        let s = SCStream(filter: SCContentFilter(desktopIndependentWindow: w), configuration: config(r, scale), delegate: self)
        do { try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: frames) } catch { dlog("game view: \(error.localizedDescription)"); return }
        stream = s; dlog("game view on \(Int(r.width))x\(Int(r.height))")
        s.startCapture { [weak self] e in if let e { dlog("game view: \(e.localizedDescription)"); DispatchQueue.main.async { if self?.stream === s { self?.stream = nil } } } }
    }
    func stop() { guard let s = stream else { return }; stream = nil; s.stopCapture { _ in }; let p = pipe, w = stills; q.async { p.push(nil); w.push(nil) }; dlog("game view off") }
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
        guard t == .screen, let px = b.imageBuffer, let a = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              a[.status] as? Int == SCFrameStatus.complete.rawValue else { return }
        let p = pipe, w = stills; q.async { p.push(px); w.push(px) }
    }
    func stream(_ s: SCStream, didStopWithError e: Error) { DispatchQueue.main.async { if self.stream === s { self.stream = nil } } }
}
