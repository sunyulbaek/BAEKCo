// 폰의 S펜·손가락 입력을 보조 모니터 안의 마우스·펜 동작으로 바꾼다. 좌표는 항상 보조 모니터 안으로 제한된다.
import SwiftUI
import ApplicationServices

final class PenInput: ObservableObject {
    static let shared = PenInput()
    @Published private(set) var trusted = AXIsProcessTrusted()
    @Published var allowed = UserDefaults.standard.object(forKey: "allowInput") as? Bool ?? true {
        didSet { UserDefaults.standard.set(allowed, forKey: "allowInput"); if !allowed { release() }; Presenter.shared.sendInfo() }
    }
    var ready: Bool { allowed && trusted }
    private let src = CGEventSource(stateID: .hidSystemState)
    private var down: CGMouseButton?, last = CGPoint.zero, near = false
    private var tapAt = 0.0, tapPos = CGPoint.zero, downAt = 0.0, downPos = CGPoint.zero, clicks: Int64 = 1

    func check() { let t = AXIsProcessTrusted(); if t != trusted { trusted = t; Presenter.shared.sendInfo() } }
    func ask() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }
    /// 한 건 = 24바이트: 종류, 버튼, 도구(1=펜), 0, x, y, 필압, a, b (빅 엔디언 Float)
    func handle(_ d: Data, bounds r: CGRect) {
        if !trusted { check() }
        guard ready, !r.isEmpty else { return }
        for o in stride(from: 0, to: d.count - 23, by: 24) {
            let s = d.startIndex + o, kind = d[s], right = d[s + 1] == 1, pen = d[s + 2] == 1
            let v = (0..<5).map { d.f32(o + 4 + $0 * 4) }; guard v.allSatisfy(\.isFinite) else { continue }
            let p = CGPoint(x: r.minX + min(max(v[0], 0), 1) * (r.width - 1), y: r.minY + min(max(v[1], 0), 1) * (r.height - 1))
            let pr = min(max(v[2], 0), 1), now = CFAbsoluteTimeGetCurrent()
            if pen && !near && kind != 7 { proximity(true) }
            switch kind {
            case 1:
                release(); down = right ? .right : .left; downAt = now; downPos = p
                clicks = now - tapAt < 0.4 && hypot(p.x - tapPos.x, p.y - tapPos.y) < 10 ? clicks + 1 : 1
                mouse(right ? .rightMouseDown : .leftMouseDown, p, pen, pr, v[3], v[4])
            case 2: if let b = down { mouse(b == .right ? .rightMouseDragged : .leftMouseDragged, p, pen, pr, v[3], v[4]) }
            case 3:
                guard let b = down else { break }
                mouse(b == .right ? .rightMouseUp : .leftMouseUp, p, pen, 0, 0, 0); down = nil
                tapAt = now - downAt < 0.2 && hypot(p.x - downPos.x, p.y - downPos.y) < 6 ? now : 0; tapPos = p
            case 4: if down == nil { mouse(.mouseMoved, p, pen, 0, v[3], v[4]) }
            case 6:
                if let e = CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 2, wheel1: Int32(max(-400, min(400, v[4]))), wheel2: Int32(max(-400, min(400, v[3]))), wheel3: 0) {
                    if hypot(last.x - p.x, last.y - p.y) > 40 { mouse(.mouseMoved, p, false, 0, 0, 0) }
                    e.location = p; e.post(tap: .cghidEventTap)
                }
            case 7: if near { proximity(false) }
            default: break
            }
        }
    }
    private func mouse(_ t: CGEventType, _ p: CGPoint, _ pen: Bool, _ pressure: Double, _ tx: Double, _ ty: Double) {
        guard let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: down ?? .left) else { return }
        if t != .mouseMoved { e.setIntegerValueField(.mouseEventClickState, value: clicks) }
        e.setIntegerValueField(.mouseEventDeltaX, value: Int64(p.x - last.x)); e.setIntegerValueField(.mouseEventDeltaY, value: Int64(p.y - last.y))
        if pen {
            e.setIntegerValueField(.mouseEventSubtype, value: 1)
            e.setIntegerValueField(.tabletEventDeviceID, value: 1)
            e.setDoubleValueField(.tabletEventPointPressure, value: pressure)
            e.setDoubleValueField(.tabletEventTiltX, value: tx); e.setDoubleValueField(.tabletEventTiltY, value: ty)
        }
        e.setDoubleValueField(.mouseEventPressure, value: pen ? pressure : down == nil ? 0 : 1)
        last = p; e.post(tap: .cghidEventTap)
    }
    private func proximity(_ on: Bool) {
        near = on
        guard let e = CGEvent(source: src) else { return }
        e.type = .tabletProximity
        e.setIntegerValueField(.tabletProximityEventDeviceID, value: 1)
        e.setIntegerValueField(.tabletProximityEventPointerID, value: 1)
        e.setIntegerValueField(.tabletProximityEventPointerType, value: 1)
        e.setIntegerValueField(.tabletProximityEventCapabilityMask, value: 0x0400 | 0x0080 | 0x0100)
        e.setIntegerValueField(.tabletProximityEventEnterProximity, value: on ? 1 : 0)
        e.post(tap: .cghidEventTap)
    }
    /// 연결이 끊기거나 화면을 끌 때 버튼이 눌린 채 남지 않게
    func release() {
        if let b = down { mouse(b == .right ? .rightMouseUp : .leftMouseUp, last, false, 0, 0, 0); down = nil }
        if near { proximity(false) }
    }
    func undo(redo: Bool = false) {
        guard ready else { return }
        for d in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: 6, keyDown: d) else { continue }
            e.flags = redo ? [.maskCommand, .maskShift] : .maskCommand; e.post(tap: .cghidEventTap)
        }
    }
}
