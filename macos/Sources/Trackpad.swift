// 폰을 트랙패드로. 고른 모니터의 화면을 폰으로 보내고, 폰의 손가락 움직임으로 커서를 옮긴다.
// 커서는 영상에 넣지 않고 자리만 따로 보낸다. 폰이 직접 그려서 더 빠르고 또렷하다.
import AppKit
import ScreenCaptureKit

final class Trackpad {
    static let shared = Trackpad()
    private struct Seat { var id: CGDirectDisplayID, see = true, told = CGPoint(x: -9, y: -9) }
    // 모두 메인에서
    private var seats: [ObjectIdentifier: Seat] = [:], casts: [CGDirectDisplayID: ScreenCast] = [:], idle: [CGDirectDisplayID: Double] = [:]
    private var timer: Timer?, sweep: Timer?
    private let src = CGEventSource(stateID: .hidSystemState)
    private var held: CGMouseButton?, holder: ObjectIdentifier?, clicks: Int64 = 1, at = CGPoint.zero, scroll = CGPoint.zero
    static let dry = ProcessInfo.processInfo.environment["BAEKCO_DRY"] != nil      // 시험용: 진짜 커서를 움직이지 않는다
    private var ready: Bool { Self.dry || PenInput.shared.ready }
    private var cursor: CGPoint? { Self.dry ? at : CGEvent(source: nil)?.location }
    private func emit(_ e: CGEvent?, _ s: @autoclosure () -> String) { if Self.dry { dlog("track " + s()) } else { e?.post(tap: .cghidEventTap) } }
    private var server: Server { Presenter.shared.server }

    /// 폰에 알려 줄 모니터 목록. 폰 자신(보조 모니터)은 꺼져 있어도 넣는다
    static func screens() -> [[String: Any]] {
        let side = SideDisplay.shared.screenID
        var l: [[String: Any]] = NSScreen.screens.compactMap { s in
            guard let id = (s.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value, id != side else { return nil }
            return ["id": Int(id), "name": s.localizedName, "kind": CGDisplayIsBuiltin(id) != 0 ? "mac" : "ext", "w": Int(s.frame.width), "h": Int(s.frame.height)]
        }
        l.sort { a, b in (a["kind"] as! String == "mac" ? 0 : 1, a["id"] as! Int) < (b["kind"] as! String == "mac" ? 0 : 1, b["id"] as! Int) }
        l.append(["id": Int(side ?? 0), "name": "", "kind": "phone", "w": SideDisplay.shared.size.px.0, "h": SideDisplay.shared.size.px.1])
        return l
    }

    /// 이 폰이 보고 있는 모니터의 자리
    func bounds(_ who: ObjectIdentifier) -> CGRect? { seats[who].map { CGDisplayBounds($0.id) } }
    func want(_ who: ObjectIdentifier, _ id: CGDirectDisplayID, _ see: Bool = true) {
        if id == 0 || CGDisplayIsActive(id) == 0 {
            if holder == who { release() }; if seats[who] != nil { PenInput.shared.release() }
            seats[who] = nil; server.track(who, nil); tidy(); return
        }
        let same = seats[who]?.id == id; seats[who] = Seat(id: id, see: see)
        let r = CGDisplayBounds(id), p = cursor ?? .zero
        if !same, ready, held == nil, !r.contains(p) { jump(.init(x: r.midX, y: r.midY)) }
        if see {
            let c = casts[id] ?? ScreenCast(id, server.queue) { [weak self] in self?.lost(id) }
            casts[id] = c; idle[id] = nil; c.start(); server.track(who, c.pipe)
        } else { server.track(who, nil) }
        tidy()
        if timer == nil { timer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.tell() } }
    }
    private func lost(_ id: CGDirectDisplayID) {
        casts[id]?.stop(); casts[id] = nil
        for (w, s) in seats where s.id == id { server.track(w, nil); seats[w] = nil }
        tidy(); Presenter.shared.sendInfo()
    }
    /// 안 보는 화면은 잠깐 두었다가 멈춘다(모니터를 오갈 때 바로 나오게)
    private func tidy() {
        let now = CFAbsoluteTimeGetCurrent(), used = Set(seats.values.filter(\.see).map(\.id))
        for (id, c) in casts where !used.contains(id) { if let t = idle[id] { if now - t > 4 { c.stop(); casts[id] = nil; idle[id] = nil } } else { idle[id] = now } }
        if seats.isEmpty { timer?.invalidate(); timer = nil }
        let more = casts.keys.contains { !used.contains($0) }
        if more, sweep == nil { sweep = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tidy() } } else if !more { sweep?.invalidate(); sweep = nil }
    }
    /// 커서 자리(0~1). 다른 모니터에 있으면 음수
    private func tell() {
        guard let p = cursor else { return }
        for (w, s) in seats {
            let r = CGDisplayBounds(s.id); guard r.width > 1 else { lost(s.id); return }
            let n = r.contains(p) ? CGPoint(x: (p.x - r.minX) / r.width, y: (p.y - r.minY) / r.height) : CGPoint(x: -1, y: -1)
            guard n != s.told else { continue }
            seats[w]?.told = n; var d = Data()
            for v in [n.x, n.y] { var b = Float(v).bitPattern.bigEndian; d.append(Data(bytes: &b, count: 4)) }
            server.cursor(w, d)
        }
    }

    // ---- 입력. 한 건 = 12바이트: 종류, a, b, 0, x, y (빅 엔디언 Float) ----
    func handle(_ who: ObjectIdentifier, _ d: Data) {
        PenInput.shared.check()
        guard ready, seats[who] != nil else { return }
        for o in stride(from: 0, to: d.count - 11, by: 12) {
            let s = d.startIndex + o, a = d[s + 1], x = d.f32(o + 4), y = d.f32(o + 8)
            guard x.isFinite, y.isFinite else { continue }
            switch d[s] {
            case 1: if let s = seats[who] { move(x, y, s, who) }
            case 2:
                release(); held = a == 1 ? .right : .left; holder = who; clicks = Int64(max(1, min(3, d[s + 2])))
                sync(); post(a == 1 ? .rightMouseDown : .leftMouseDown)
            case 3: if holder == who { release() }
            case 4:
                scroll.x += max(-900, min(900, x)); scroll.y += max(-900, min(900, y))
                let h = Int32(scroll.x), v = Int32(scroll.y); guard h != 0 || v != 0 else { break }
                scroll.x -= CGFloat(h); scroll.y -= CGFloat(v)
                emit(CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 2, wheel1: v, wheel2: h, wheel3: 0), "scroll \(h) \(v)")
            case 5: swipe(a)
            default: break
            }
        }
        tell()
    }
    /// 폰 키보드. 글자는 자판 배열과 상관없이 그대로 들어간다
    func type(_ who: ObjectIdentifier, _ o: [String: Any]) {
        PenInput.shared.check(); guard ready, seats[who] != nil else { return }
        for _ in 0..<min(200, max(0, o["del"] as? Int ?? 0)) { stroke(51, []) }
        if let s = o["text"] as? String {
            for c in s.prefix(2000) {
                if c == "\n" { stroke(36, []); continue }
                let u = Array(String(c).utf16)
                for d in [true, false] { if let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: d) { e.flags = []; e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u); emit(e, "text \(u.count) \(d)") } }
            }
        }
        if let k = o["key"] as? Int, (0...127).contains(k) {
            let m = o["mods"] as? Int ?? 0; var f: CGEventFlags = []
            if m & 1 != 0 { f.insert(.maskCommand) }; if m & 2 != 0 { f.insert(.maskControl) }; if m & 4 != 0 { f.insert(.maskAlternate) }; if m & 8 != 0 { f.insert(.maskShift) }
            stroke(CGKeyCode(k), f)
        }
    }
    private func stroke(_ k: CGKeyCode, _ f: CGEventFlags) {
        for d in [true, false] { if let e = CGEvent(keyboardEventSource: src, virtualKey: k, keyDown: d) { e.flags = (123...126).contains(k) ? f.union([.maskSecondaryFn, .maskNumericPad]) : f; emit(e, "key \(k) \(f.rawValue) \(d)") } }
    }
    /// 진짜 마우스로 옮긴 자리에서 이어 간다. 소수점 아래는 잃지 않는다
    private func sync() { if let p = cursor, hypot(p.x - at.x, p.y - at.y) > 1.5 { at = p } }
    private func move(_ x: Double, _ y: Double, _ seat: Seat, _ who: ObjectIdentifier) {
        let id = seat.id; sync(); var p = CGPoint(x: at.x + x, y: at.y + y); var r = CGDisplayBounds(id)
        // 끌고 있을 때만 옆 모니터로 넘어간다. 그 밖에는 보고 있는 모니터 안에 머문다
        if held != nil, !r.contains(p), let n = Self.display(at: p), n != id { want(who, n, seat.see); server.tell(who, ["t": "screen", "id": Int(n)]); r = CGDisplayBounds(n) }
        p.x = min(max(p.x, r.minX), r.maxX - 1); p.y = min(max(p.y, r.minY), r.maxY - 1)
        let dx = p.x - at.x, dy = p.y - at.y; at = p
        post(held == .right ? .rightMouseDragged : held == .left ? .leftMouseDragged : .mouseMoved, dx, dy)
    }
    private static func display(at p: CGPoint) -> CGDirectDisplayID? { var id: CGDirectDisplayID = 0, n: UInt32 = 0; return CGGetDisplaysWithPoint(p, 1, &id, &n) == .success && n > 0 ? id : nil }
    private func jump(_ p: CGPoint) { at = p; post(.mouseMoved) }
    private func post(_ t: CGEventType, _ dx: Double = 0, _ dy: Double = 0) {
        guard let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: at, mouseButton: held ?? .left) else { return }
        if t != .mouseMoved { e.setIntegerValueField(.mouseEventClickState, value: clicks) }
        e.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx.rounded())); e.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy.rounded()))
        emit(e, "\(t.rawValue) x\(clicks) \(Int(at.x)),\(Int(at.y))")
    }
    /// 폰이 끊기거나 나가도 버튼이 눌린 채 남지 않게
    private func release() { guard let b = held else { return }; sync(); post(b == .right ? .rightMouseUp : .leftMouseUp); held = nil; holder = nil }
    /// 세 손가락: 1 위(모든 창 보기) 2 아래(이 앱의 창) 3 왼쪽 4 오른쪽(데스크탑 넘기기)
    private func swipe(_ n: UInt8) {
        guard let k: CGKeyCode = [1: 126, 2: 125, 3: 124, 4: 123][n] else { return }
        for down in [true, false] { if let e = CGEvent(keyboardEventSource: src, virtualKey: k, keyDown: down) { e.flags = [.maskControl, .maskSecondaryFn, .maskNumericPad]; emit(e, "key \(k) \(down)") } }
    }
}

/// 모니터 하나를 찍는 줄기
private final class ScreenCast: NSObject, SCStreamOutput, SCStreamDelegate {
    let pipe: VideoPipe
    private let id: CGDirectDisplayID, q: DispatchQueue, frames = DispatchQueue(label: "screen frames", qos: .userInteractive), gone: () -> Void
    private var stream: SCStream?, on = false
    init(_ id: CGDirectDisplayID, _ q: DispatchQueue, _ gone: @escaping () -> Void) { self.id = id; self.q = q; self.gone = gone; pipe = VideoPipe(q, game: true, sharp: true) }
    func start(_ tries: Int = 8) {
        guard !on else { return }
        guard CGPreflightScreenCaptureAccess() else { return }
        on = true; find(tries)
    }
    private func find(_ tries: Int) {
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { c, e in
            DispatchQueue.main.async {
                guard self.on, self.stream == nil else { return }
                guard let d = c?.displays.first(where: { $0.displayID == self.id }) else {
                    if tries > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.find(tries - 1) } } else { dlog("trackpad view: \(e?.localizedDescription ?? "no display")"); self.gone() }
                    return
                }
                let cfg = SCStreamConfiguration(), m = CGDisplayCopyDisplayMode(self.id), pw = Double(m?.pixelWidth ?? d.width), ph = Double(m?.pixelHeight ?? d.height), k = min(1, 2048 / max(pw, ph))
                cfg.width = Int(pw * k) / 2 * 2; cfg.height = Int(ph * k) / 2 * 2; cfg.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange; cfg.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
                cfg.showsCursor = false; cfg.minimumFrameInterval = CMTime(value: 1, timescale: 60); cfg.queueDepth = 5
                let s = SCStream(filter: SCContentFilter(display: d, excludingWindows: []), configuration: cfg, delegate: self)
                do { try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.frames) } catch { dlog("trackpad view: \(error.localizedDescription)"); self.gone(); return }
                self.stream = s; dlog("trackpad view on \(cfg.width)x\(cfg.height)")
                s.startCapture { e in if let e { dlog("trackpad view: \(e.localizedDescription)"); DispatchQueue.main.async { if self.stream === s { self.gone() } } } }
            }
        }
    }
    func stop() { on = false; let s = stream; stream = nil; s?.stopCapture { _ in }; let p = pipe; q.async { p.push(nil) }; if s != nil { dlog("trackpad view off") } }
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
        guard t == .screen, let px = b.imageBuffer, let a = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let st = a[.status] as? Int, st == SCFrameStatus.complete.rawValue else { return }
        q.async { [weak self] in self?.pipe.push(px) }
    }
    func stream(_ s: SCStream, didStopWithError e: Error) { DispatchQueue.main.async { if self.stream === s { self.stream = nil; self.gone() } } }
}
