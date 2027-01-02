// 키보드도 한 사람 몫의 조이스틱으로. 키보드 하나를 화살표 쪽과 WASD 쪽으로 나눠 두 명까지.
// 어느 쪽을 쓰는지만 정해 BAEKGAME 에 알리고, 키는 게임이 직접 읽는다(BAEKCo 는 키 입력을 보지 않는다).
import SwiftUI

struct KeySide: Identifiable, Equatable {
    let id: String, move: String, buttons: [(at: String, key: String)]
    var name: String { id == "K1" ? L("키보드 · 화살표 쪽", "Keyboard · Arrow side") : L("키보드 · WASD 쪽", "Keyboard · WASD side") }
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    // BAEKGAME 의 KeyZone 과 같아야 한다
    static let all = [KeySide(id: "K1", move: "← ↑ ↓ →", buttons: [("A", "Z"), ("B", "X"), ("X", "C"), ("Y", "V"), ("L1", "B"), ("R1", "N"), ("START", "Enter"), ("SELECT", "⇧")]),
                      KeySide(id: "K2", move: "W A S D", buttons: [("A", "J"), ("B", "K"), ("X", "U"), ("Y", "I"), ("L1", "O"), ("R1", "P"), ("START", "2"), ("SELECT", "1")])]
}
final class Keyboards: ObservableObject {
    static let shared = Keyboards()
    struct Entry: Codable, Equatable { var id: String, name: String }
    @Published private(set) var saved: [Entry] = (UserDefaults.standard.data(forKey: "keyboards").flatMap { try? JSONDecoder().decode([Entry].self, from: $0) }) ?? []
    @Published private(set) var seats: [String: SeatOf] = [:]
    struct SeatOf: Equatable { var n: Int, color: String, nick: String }

    func start() { tell() }
    func entry(_ k: KeySide) -> Entry? { saved.first { $0.id == k.id } }
    func add(_ k: KeySide) { if entry(k) == nil { saved.append(.init(id: k.id, name: "")); saved.sort { $0.id < $1.id }; store() } }
    func remove(_ k: KeySide) { saved.removeAll { $0.id == k.id }; store() }
    func rename(_ k: KeySide, _ n: String) { if let i = saved.firstIndex(where: { $0.id == k.id }) { saved[i].name = String(n.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20)); store() } }
    func seat(_ id: String, _ n: Int, _ c: String, _ nick: String) { let s = SeatOf(n: n, color: c, nick: nick); if seats[id] != s { seats[id] = s } }
    func clearSeats() { if !seats.isEmpty { seats = [:] } }
    private func store() { if let d = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(d, forKey: "keyboards") }; tell() }
    /// 하나도 없으면 빈 목록 = BAEKGAME 이 알아서
    private func tell() { PadHub.shared.keyboards(saved.map { ["id": $0.id, "name": $0.name] }) }
}
struct KeyboardPanel: View {
    @ObservedObject private var k = Keyboards.shared
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("키보드", "Keyboard")).font(.system(size: 17, weight: .bold))
                    Text(L("키보드 하나로 두 명까지 할 수 있어요. 쓸 쪽만 등록하세요.", "Up to two people can share one keyboard. Register only the sides you use.")).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                ForEach(KeySide.all) { s in Divider(); KeyRow(s: s, e: k.entry(s), seat: k.seats[s.id]) }
            }
        }
    }
}
private struct KeyRow: View {
    let s: KeySide, e: Keyboards.Entry?, seat: Keyboards.SeatOf?
    @State private var editing = false
    @State private var name = ""
    /// 자리가 있으면 게임 속 이름표를 보여 준다(같은 이름이 있으면 게임이 다른 이름을 준다)
    private var shown: String { guard let e else { return "" }; if let q = seat, q.n > 0, !q.nick.isEmpty { return q.nick }; return e.name }
    private func save() { Keyboards.shared.rename(s, name); editing = false }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if e != nil, let q = seat, q.n > 0 { Text("P\(q.n)").font(.system(size: 17, weight: .heavy)).foregroundStyle(Color(hex: q.color)).frame(width: 32) }
                else { Image(systemName: "keyboard").font(.system(size: 16)).foregroundStyle(e != nil ? .primary : .tertiary).frame(width: 32) }
                VStack(alignment: .leading, spacing: 2) {
                    if editing { TextField(L("쓰는 사람 이름", "Player name"), text: $name).textFieldStyle(.roundedBorder).frame(maxWidth: 200).onSubmit(save) }
                    else { Text(shown.isEmpty ? s.name : shown).font(.system(size: 14, weight: .semibold)).lineLimit(1) }
                    Text(e == nil ? L("등록 안 함", "Not registered") : shown.isEmpty ? L("준비됐어요", "Ready") : s.name).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Circle().fill(e != nil ? Color.green : Color.primary.opacity(0.2)).frame(width: 8, height: 8).accessibilityHidden(true)
                if e == nil { Button(L("등록", "Register")) { Keyboards.shared.add(s) }.buttonStyle(Solid()) }
                else if editing { Button(L("취소", "Cancel")) { editing = false }.buttonStyle(Soft()); Button(L("저장", "Save"), action: save).buttonStyle(Solid()) }
                else { Menu { Button(L("이름 바꾸기", "Rename")) { name = e?.name ?? ""; editing = true }; Button(L("등록 해제", "Unregister")) { Keyboards.shared.remove(s) } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(L("더 보기", "More")) }
            }
            HStack(spacing: 14) {
                cap(L("이동", "Move"), s.move)
                ForEach(s.buttons.prefix(6), id: \.at) { cap($0.at, $0.key) }
                Spacer(minLength: 0)
            }.padding(.leading, 44).opacity(e == nil ? 0.5 : 1)
        }
    }
    private func cap(_ t: String, _ key: String) -> some View {
        HStack(spacing: 5) {
            Text(t).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            Text(key).font(.system(size: 11.5, weight: .bold)).padding(.horizontal, 6).padding(.vertical, 3).background(Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
        }.fixedSize().accessibilityElement(children: .combine)
    }
}
