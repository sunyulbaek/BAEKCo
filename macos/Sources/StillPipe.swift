// 웹 조이스틱(손님)에게 가는 화면. http 주소의 브라우저는 영상 해독기를 쓸 수 없어서 그림을 이어 보낸다.
// 폰이 '받았다'고 답한 만큼만 보내므로 느린 망에서는 장면을 건너뛸 뿐 밀리지 않는다. 서버 큐(q)에서만 부른다
import CoreImage
import Foundation
import ImageIO

final class StillPipe {
    private let q: DispatchQueue, work = DispatchQueue(label: "game stills", qos: .userInteractive)
    private static let ci = CIContext(options: [.cacheIntermediates: false])
    private static let steps: [(w: CGFloat, q: Double)] = [(560, 0.45), (720, 0.5), (840, 0.55), (960, 0.6)]
    /// 그림 번호는 줄기가 바뀌어도 이어서 센다. 되돌아가면 폰이 옛 그림으로 알고 버린다
    private static var serial = UInt32(truncatingIfNeeded: Int(Date().timeIntervalSince1970 - 1_798_000_000) * 64)      // 앱을 다시 켜도 앞선 번호보다 크다
    private var members: [ObjectIdentifier: WebSocket] = [:]
    private var latest: CVPixelBuffer?, shot: UInt32 = 0, busy = false, next = 0.0, later = false, step = 2, tuned = 0.0, good = 0
    init(_ q: DispatchQueue) { self.q = q }
    func enter(_ w: WebSocket) { members[ObjectIdentifier(w)] = w; w.sent = [:]; w.shot = 0; pump() }
    func leave(_ w: WebSocket) { members[ObjectIdentifier(w)] = nil; w.sent = [:] }
    func push(_ px: CVPixelBuffer?) { latest = px; if px != nil { Self.serial &+= 1; shot = Self.serial; if !members.isEmpty { pump() } } }
    func got(_ w: WebSocket, _ n: UInt32) {
        if let at = w.sent[n] { w.slow = w.slow * 0.85 + (CFAbsoluteTimeGetCurrent() - at) * 0.15 }
        w.sent = w.sent.filter { $0.key > n }; tune(); pump()
    }
    private func pump() {
        guard !busy, let px = latest, members.values.contains(where: { $0.sent.count < 2 && $0.shot != shot }) else { return }
        let now = CFAbsoluteTimeGetCurrent()
        if now < next {                                 // 1초에 30장까지
            if !later { later = true; q.asyncAfter(deadline: .now() + (next - now)) { [weak self] in self?.later = false; self?.pump() } }
            return
        }
        busy = true; next = max(next + 1 / 30, now + 0.02); let n = shot, s = Self.steps[step]
        work.async { [weak self] in
            let d: Data? = autoreleasepool {
                let i = CIImage(cvPixelBuffer: px), k = min(1, s.w / i.extent.width)
                return Self.ci.jpegRepresentation(of: k < 1 ? i.transformed(by: .init(scaleX: k, y: k)) : i, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                  options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): s.q])
            }
            guard let self else { return }
            self.q.async {
                self.busy = false; guard let d else { return }
                var b = n.bigEndian; let all = Data(bytes: &b, count: 4) + d, t = CFAbsoluteTimeGetCurrent()
                for w in self.members.values where w.sent.count < 2 && w.shot != n { w.sent[n] = t; w.shot = n; w.picture(all) }
                self.pump()
            }
        }
    }
    /// 보통 폰의 형편에 맞춘다. 한 대가 느려도 나머지 화질은 그대로 둔다(느린 폰은 장면만 덜 받는다)
    private func tune() {
        let now = CFAbsoluteTimeGetCurrent(); guard now - tuned > 1, !members.isEmpty else { return }
        tuned = now; let l = members.values.map(\.slow).sorted(), mid = l[(l.count - 1) / 2]
        if mid > 0.12 { good = 0; step = max(0, step - 1) } else if mid < 0.06 { good += 1; if good > 4 { good = 0; step = min(Self.steps.count - 1, step + 1) } } else { good = 0 }
    }
}
