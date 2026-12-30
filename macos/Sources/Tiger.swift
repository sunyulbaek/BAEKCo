// BAEKCo 마스코트 '백호' — 앱 아이콘·화면·메뉴 막대가 모두 이 그림 하나를 쓴다.
// 이마의 줄무늬 = 무선 신호(연결). 연결 중이면 신호가 차오르고, 쉬는 중이면 눈을 감는다.
import SwiftUI

enum TigerMood { case awake, asleep, searching }

struct TigerPainter {
    static let blue = Color(red: 0.20, green: 0.56, blue: 1.0)
    static let pink = Color(red: 1.0, green: 0.62, blue: 0.66)

    /// 100×100 좌표계. signal: 켜진 신호 줄무늬 수(0...3)
    static func draw(_ g: inout GraphicsContext, size: CGSize, mood: TigerMood, signal: Int, outline: Bool) {
        let k = min(size.width, size.height) / 100
        g.scaleBy(x: k, y: k)
        let ink = Color(red: 0.07, green: 0.07, blue: 0.09)
        func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
        }
        func line(_ w: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }

        // 귀 + 얼굴
        var head = Path(roundedRect: CGRect(x: 9, y: 19, width: 82, height: 71), cornerSize: CGSize(width: 37, height: 35), style: .continuous)
        for x in [23.0, 77.0] { head = head.union(oval(x, 25, 14.5, 14.5)) }
        g.fill(head, with: .color(.white))
        if outline { g.stroke(head, with: .color(ink.opacity(0.9)), lineWidth: 3) }
        for x in [22.5, 77.5] { g.fill(oval(x, 24.5, 7, 7), with: .color(pink.opacity(0.85))) }

        // 이마: 신호 모양 줄무늬
        for i in 0..<3 {
            let r = 7.5 + CGFloat(i) * 7.2
            var a = Path()
            a.addArc(center: CGPoint(x: 50, y: 49), radius: r, startAngle: .degrees(-128), endAngle: .degrees(-52), clockwise: false)
            g.stroke(a, with: .color(ink.opacity(i < signal ? 1 : 0.16)), style: line(4.4))
        }
        // 볼 줄무늬
        for s in [CGFloat(1), -1] {
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 50 + s * x, y: y) }
            for (y0, y1, len) in [(50.0, 52.5, 10.0), (60.0, 60.5, 8.5)] as [(CGFloat, CGFloat, CGFloat)] {
                var c = Path(); c.move(to: p(38.5, y0)); c.addLine(to: p(38.5 - len, y1))
                g.stroke(c, with: .color(ink), style: line(4.2))
            }
            g.fill(oval(50 + s * 27, 70, 5.4, 3.4), with: .color(pink.opacity(0.75)))
            // 눈
            if mood == .asleep {
                var e = Path(); e.move(to: p(11.5, 59)); e.addQuadCurve(to: p(22.5, 59), control: p(17, 64.5))
                g.stroke(e, with: .color(ink), style: line(3.4))
            } else {
                g.fill(oval(50 + s * 17, 59, 6.2, 7.2), with: .color(ink))
                g.fill(oval(50 + s * 17, 60.6, 4.3, 4.9), with: .color(blue))
                g.fill(oval(50 + s * 17, 60, 2.7, 3.4), with: .color(ink))
                g.fill(oval(50 + s * 17 + 2, 56.2, 2.2, 2.2), with: .color(.white))
            }
        }
        // 코와 입
        var nose = Path(); nose.move(to: CGPoint(x: 45.6, y: 67.5)); nose.addLine(to: CGPoint(x: 54.4, y: 67.5)); nose.addLine(to: CGPoint(x: 50, y: 71.8)); nose.closeSubpath()
        g.fill(nose, with: .color(pink)); g.stroke(nose, with: .color(pink), style: line(2.6))
        var m = Path()
        m.move(to: CGPoint(x: 50, y: 73)); m.addQuadCurve(to: CGPoint(x: 42.5, y: 76), control: CGPoint(x: 48.5, y: 79.5))
        m.move(to: CGPoint(x: 50, y: 73)); m.addQuadCurve(to: CGPoint(x: 57.5, y: 76), control: CGPoint(x: 51.5, y: 79.5))
        g.stroke(m, with: .color(ink), style: line(2.8))
    }
}

struct Tiger: View {
    var mood: TigerMood = .awake
    var outline = false
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        if mood == .searching && !calm {
            TimelineView(.periodic(from: .now, by: 0.35)) { t in
                face(Int(t.date.timeIntervalSinceReferenceDate / 0.35) % 4)
            }
        } else { face(mood == .asleep ? 0 : 3) }
    }
    private func face(_ n: Int) -> some View {
        Canvas { g, s in TigerPainter.draw(&g, size: s, mood: mood, signal: n, outline: outline) }
            .aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}

/// 앱 아이콘: 검정 카드 위의 백호
struct AppIconArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.17), Color(white: 0.03)], startPoint: .top, endPoint: .bottom))
            Tiger().padding(118).offset(y: -8)
        }
        .frame(width: 824, height: 824).padding(100)
    }
}

/// 메뉴 막대용 단색 백호 (켜짐: 채움 / 꺼짐: 흐리게)
func menuBarTiger(active: Bool) -> NSImage {
    let img = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
        let c = NSGraphicsContext.current!.cgContext
        c.setAlpha(active ? 1 : 0.55)
        c.setFillColor(.black)
        c.fillEllipse(in: CGRect(x: 1.6, y: 1, width: 6, height: 6)); c.fillEllipse(in: CGRect(x: 12.4, y: 1, width: 6, height: 6))
        c.addPath(CGPath(roundedRect: CGRect(x: 1, y: 2.6, width: 18, height: 14.6), cornerWidth: 7.2, cornerHeight: 7.2, transform: nil)); c.fillPath()
        c.setBlendMode(.clear)
        c.fillEllipse(in: CGRect(x: 5.1, y: 9.4, width: 2.5, height: 3)); c.fillEllipse(in: CGRect(x: 12.4, y: 9.4, width: 2.5, height: 3))
        c.setLineWidth(1.25); c.setLineCap(.round)
        for r in [2.0, 4.4] { c.addArc(center: CGPoint(x: 10, y: 8.6), radius: r, startAngle: -2.25, endAngle: -0.89, clockwise: false); c.strokePath() }
        return true
    }
    img.isTemplate = true
    return img
}
