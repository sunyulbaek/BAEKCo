// 맥에 꽂거나 블루투스로 붙인 진짜 조이스틱. 등록해 두면 켜졌는지 바로 보인다
import SwiftUI
import IOKit.hid

struct Stick: Identifiable, Equatable {
    let id: String
    var name: String, wireless: Bool, on: Bool, active: Bool, saved: Bool, seat: Int?, color: String
}
final class Sticks: ObservableObject {
    static let shared = Sticks()
    private struct Saved: Codable { var id: String, name: String, wireless: Bool }
    private struct Live { var id: String, name: String, wireless: Bool, active = false }
    @Published private(set) var list: [Stick] = []
    var ready: Int { list.filter { $0.on && $0.active }.count }
    private var saved: [Saved] = (UserDefaults.standard.data(forKey: "sticks").flatMap { try? JSONDecoder().decode([Saved].self, from: $0) }) ?? []
    private var live: [IOHIDDevice: Live] = [:], seats: [String: (Int, String)] = [:]
    private var hid: IOHIDManager?

    func start() {
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone)); hid = m
        let want = [kHIDUsage_GD_Joystick, kHIDUsage_GD_GamePad].map { [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: $0] }
        IOHIDManagerSetDeviceMatchingMultiple(m, want as CFArray)
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(m, { c, _, _, d in Unmanaged<Sticks>.fromOpaque(c!).takeUnretainedValue().added(d) }, me)
        IOHIDManagerRegisterDeviceRemovalCallback(m, { c, _, _, d in Unmanaged<Sticks>.fromOpaque(c!).takeUnretainedValue().gone(d) }, me)
        IOHIDManagerRegisterInputValueCallback(m, { c, _, _, v in
            let e = IOHIDValueGetElement(v)
            guard IOHIDElementGetUsagePage(e) == kHIDPage_Button, IOHIDValueGetIntegerValue(v) != 0 else { return }
            Unmanaged<Sticks>.fromOpaque(c!).takeUnretainedValue().pressed(IOHIDElementGetDevice(e))
        }, me)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let r = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone)); if r != kIOReturnSuccess { dlog("hid open \(r)") }
        rebuild()
    }
    private func added(_ d: IOHIDDevice) {
        guard live[d] == nil else { return }
        func n(_ k: String) -> Int { IOHIDDeviceGetProperty(d, k as CFString) as? Int ?? 0 }
        func s(_ k: String) -> String { (IOHIDDeviceGetProperty(d, k as CFString) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let serial = s(kIOHIDSerialNumberKey), base = String(format: "hid-%04x-%04x", n(kIOHIDVendorIDKey), n(kIOHIDProductIDKey))
        let key = serial.isEmpty ? base : base + "-" + serial.filter { $0.isLetter || $0.isNumber }.prefix(20)
        // 같은 제품이 여러 개면 빈 번호를 준다
        let used = Set(live.values.map(\.id)); var id = key, i = 2; while used.contains(id) { id = "\(key)-\(i)"; i += 1 }
        let name = s(kIOHIDProductKey); live[d] = Live(id: id, name: name.isEmpty ? L("조이스틱", "Controller") : name, wireless: s(kIOHIDTransportKey).lowercased().contains("bluetooth"))
        dlog("stick on \(base)"); rebuild()
    }
    private func gone(_ d: IOHIDDevice) { if let x = live.removeValue(forKey: d) { seats[x.id] = nil; dlog("stick off"); rebuild() } }
    private func pressed(_ d: IOHIDDevice) { if live[d]?.active == false { live[d]?.active = true; rebuild() } }

    func register(_ s: Stick) { if !saved.contains(where: { $0.id == s.id }) { saved.append(.init(id: s.id, name: s.name, wireless: s.wireless)); store() } }
    func rename(_ s: Stick, _ n: String) { let t = String(n.trimmingCharacters(in: .whitespaces).prefix(20)); if !t.isEmpty, let i = saved.firstIndex(where: { $0.id == s.id }) { saved[i].name = t; store() } }
    func forget(_ s: Stick) { saved.removeAll { $0.id == s.id }; store() }
    private func store() { if let d = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(d, forKey: "sticks") }; rebuild() }
    func seat(_ id: String, _ n: Int, _ c: String) { seats[id] = (n, c); rebuild() }
    func clearSeats() { if !seats.isEmpty { seats = [:]; rebuild() } }

    private func rebuild() {
        let by = Dictionary(uniqueKeysWithValues: live.values.map { ($0.id, $0) })
        var l = saved.map { s in Stick(id: s.id, name: s.name, wireless: s.wireless, on: by[s.id] != nil, active: by[s.id]?.active ?? false, saved: true, seat: seats[s.id]?.0, color: seats[s.id]?.1 ?? "") }
        let known = Set(saved.map(\.id))
        l += live.values.filter { !known.contains($0.id) }.sorted { $0.id < $1.id }.map { Stick(id: $0.id, name: $0.name, wireless: $0.wireless, on: true, active: $0.active, saved: false, seat: seats[$0.id]?.0, color: seats[$0.id]?.1 ?? "") }
        l = l.filter(\.on) + l.filter { !$0.on }
        if l != list { list = l; PadHub.shared.sticks(l) }
    }
}
