// 보조 모니터: 맥에 가상 화면을 하나 추가하고 그 화면을 폰·태블릿 브라우저로 보낸다. 끄면 바로 사라진다.
import SwiftUI
import ScreenCaptureKit
import CoreImage

enum DisplaySize: String, CaseIterable, Identifiable {
    case phone, tablet
    var id: String { rawValue }
    var label: String { self == .phone ? L("폰 (가로)", "Phone (landscape)") : L("태블릿", "Tablet") }
    var px: (Int, Int) { self == .phone ? (1560, 720) : (1366, 1024) }          // 맥에서 보이는 크기
    var video: (Int, Int) { self == .phone ? (2340, 1080) : (2048, 1536) }      // 보내는 크기 (선명하게)
}

final class SideDisplay: NSObject, ObservableObject, SCStreamOutput, SCStreamDelegate {
    static let shared = SideDisplay()
    @Published private(set) var isOn = false
    @Published private(set) var error: String?
    @Published private(set) var needsPermission = false
    @Published var size = DisplaySize(rawValue: UserDefaults.standard.string(forKey: "displaySize") ?? "") ?? .phone {
        didSet { UserDefaults.standard.set(size.rawValue, forKey: "displaySize"); if isOn { turnOff(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.turnOn() } } }
    }
    private var display: CGVirtualDisplay?, stream: SCStream?
    private let q = DispatchQueue(label: "frames", qos: .userInteractive)
    private let ci = CIContext(options: [.cacheIntermediates: false])

    var bounds: CGRect { display.map { CGDisplayBounds($0.displayID) } ?? .zero }
    var screenID: CGDirectDisplayID? { display?.displayID }
    func set(_ on: Bool) { on ? turnOn() : turnOff() }
    private func turnOn() {
        guard !isOn else { return }
        error = nil; needsPermission = false
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            needsPermission = true; Presenter.shared.sendInfo(); return
        }
        let (w, h) = size.px
        let d = CGVirtualDisplayDescriptor()
        d.queue = .main; d.name = L("BAEKCo 보조 모니터", "BAEKCo Display")
        d.maxPixelsWide = UInt32(w * 2); d.maxPixelsHigh = UInt32(h * 2)
        d.sizeInMillimeters = CGSize(width: Double(w) * 0.2, height: Double(h) * 0.2)
        d.vendorID = 0xBAEC; d.productID = size == .phone ? 3 : 4; d.serialNum = 1
        let s = CGVirtualDisplaySettings(); s.hiDPI = 1
        s.modes = [CGVirtualDisplayMode(width: UInt32(w), height: UInt32(h), refreshRate: 60)]
        guard let v = CGVirtualDisplay(descriptor: d), v.apply(s) else { error = L("이 macOS에서는 보조 모니터를 만들지 못했어요.", "This macOS version could not create a second display."); return }
        display = v; isOn = true; dlog("side display \(v.displayID) \(w)x\(h)")
        Presenter.shared.resend()
        capture(v.displayID, w, h, tries: 8)
    }
    private func capture(_ id: UInt32, _ w: Int, _ h: Int, tries: Int) {
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { c, e in
            DispatchQueue.main.async {
                guard self.isOn, self.display?.displayID == id else { return }
                guard let sd = c?.displays.first(where: { $0.displayID == id }) else {
                    if tries > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.capture(id, w, h, tries: tries - 1) } }
                    else { self.turnOff(); self.error = L("보조 모니터 화면을 읽지 못했어요. \(e?.localizedDescription ?? "")", "Could not read the second display. \(e?.localizedDescription ?? "")") }
                    return
                }
                let cfg = SCStreamConfiguration()
                cfg.width = self.size.video.0; cfg.height = self.size.video.1; cfg.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange; cfg.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2; cfg.showsCursor = true
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: 60); cfg.queueDepth = 8
                let s = SCStream(filter: SCContentFilter(display: sd, excludingWindows: []), configuration: cfg, delegate: self)
                do { try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.q) } catch { self.error = error.localizedDescription; return }
                s.startCapture { e in if let e { DispatchQueue.main.async { self.turnOff(); self.error = e.localizedDescription } } }
                self.stream = s
            }
        }
    }
    func turnOff() {
        guard isOn else { return }
        PenInput.shared.release(); Presenter.shared.server.push(video: nil)
        isOn = false; stream?.stopCapture { _ in }; stream = nil; display = nil
        Presenter.shared.server.push(jpeg: nil); Presenter.shared.resend(); dlog("side display off")
    }
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
        guard t == .screen, let px = b.imageBuffer,
              let a = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let st = a[.status] as? Int, st == SCFrameStatus.complete.rawValue else { return }
        let srv = Presenter.shared.server
        srv.push(video: px)          // 폰 앱
        // 보는 기기가 없으면 1초에 한 장만 (배터리 절약)
        let now = CACurrentMediaTime()
        guard now - lastSent > (srv.wantsFrames ? 0.033 : 1) else { return }
        lastSent = now
        if let j = ci.jpegRepresentation(of: CIImage(cvPixelBuffer: px).transformed(by: .init(scaleX: 2 / 3, y: 2 / 3)), colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.72]) { srv.push(jpeg: j) }
    }
    private var lastSent = 0.0
    func stream(_ s: SCStream, didStopWithError e: Error) { DispatchQueue.main.async { if self.stream === s { self.turnOff(); self.error = L("보조 모니터가 멈췄어요. 다시 켜 주세요.", "The second display stopped. Turn it on again.") } } }
}
