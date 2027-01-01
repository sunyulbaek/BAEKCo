// 화면을 H.264 영상으로 압축 (맥의 하드웨어 사용, 지연 최소)
import Foundation
import VideoToolbox

final class Encoder {
    let w: Int, h: Int
    var onFrame: ((Data?, Data?, Bool) -> Void)?
    var bitrate = 6_000_000 { didSet { if bitrate != oldValue { set(kVTCompressionPropertyKey_AverageBitRate, bitrate as CFNumber) } } }
    private var s: VTCompressionSession?, n: Int64 = 0
    init?(_ w: Int, _ h: Int) {
        self.w = w; self.h = h
        for spec in [[kVTVideoEncoderSpecification_EnableLowLatencyRateControl: true] as CFDictionary, nil] where s == nil {
            VTCompressionSessionCreate(allocator: nil, width: Int32(w), height: Int32(h), codecType: kCMVideoCodecType_H264, encoderSpecification: spec,
                                       imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &s)
        }
        guard let s else { dlog("encoder failed"); return nil }
        set(kVTCompressionPropertyKey_RealTime, kCFBooleanTrue)
        set(kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse)
        set(kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_H264_High_AutoLevel)
        set(kVTCompressionPropertyKey_ExpectedFrameRate, 60 as CFNumber)
        set(kVTCompressionPropertyKey_MaxKeyFrameInterval, 3600 as CFNumber)
        set(kVTCompressionPropertyKey_AverageBitRate, bitrate as CFNumber)
        VTCompressionSessionPrepareToEncodeFrames(s)
    }
    deinit { if let s { VTCompressionSessionInvalidate(s) } }
    private func set(_ k: CFString, _ v: CFTypeRef) { if let s { VTSessionSetProperty(s, key: k, value: v) } }
    func encode(_ px: CVPixelBuffer, key: Bool) -> Bool {
        guard let s else { return false }
        n += 1
        return VTCompressionSessionEncodeFrame(s, imageBuffer: px, presentationTimeStamp: CMTime(value: n, timescale: 60), duration: .invalid,
                                               frameProperties: key ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil, infoFlagsOut: nil) { [weak self] st, _, b in
            guard let self else { return }
            guard st == noErr, let b, let bb = CMSampleBufferGetDataBuffer(b) else { self.onFrame?(nil, nil, false); return }
            var d = Data(count: CMBlockBufferGetDataLength(bb))
            _ = d.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!) }
            var i = 0                                   // 길이 표시 → 시작 표시(00 00 00 01)
            while i + 4 <= d.count { let l = Int(d.u32(i)); d.replaceSubrange(i..<(i + 4), with: [0, 0, 0, 1]); i += 4 + l }
            let a = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[CFString: Any]])?.first
            let isKey = !((a?[kCMSampleAttachmentKey_NotSync] as? Bool) ?? false)
            var cfg: Data?
            if isKey, let f = CMSampleBufferGetFormatDescription(b) {
                var c = Data(), size = Data()
                for v in [UInt16(self.w), UInt16(self.h)] { size += [UInt8(v >> 8), UInt8(v & 255)] }
                for j in 0..<2 {
                    var p: UnsafePointer<UInt8>?, l = 0
                    if CMVideoFormatDescriptionGetH264ParameterSetAtIndex(f, parameterSetIndex: j, parameterSetPointerOut: &p, parameterSetSizeOut: &l, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil) == noErr, let p { c += [0, 0, 0, 1] + Data(bytes: p, count: l) }
                }
                cfg = size + c
            }
            self.onFrame?(cfg, d, isKey)
        } == noErr
    }
}
