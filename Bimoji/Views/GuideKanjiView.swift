import SwiftUI

/// 練習用のマス（十字の点線）と、鉛筆で書いたような同じ太さの線のお手本。
/// つぎに書く画はオレンジで示し、書き始めの番号と「書く向き」に動く玉を表示する。
struct GuideKanjiView: View {
    let kanji: KanjiTemplate
    let currentIndex: Int
    let showGuide: Bool

    private let guideColor = Color(white: 0.84)
    private let doneColor = Color(white: 0.93)
    private let nextColor = Color.orange.opacity(0.38)
    private let gridColor = Color(red: 0.93, green: 0.55, blue: 0.55)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !showGuide)) { timeline in
            Canvas { ctx, size in
                let side = min(size.width, size.height)
                drawPaper(&ctx, side: side)
                guard showGuide else { return }

                let scale = CGAffineTransform(scaleX: side, y: side)
                let line = StrokeStyle(lineWidth: side * StrokeTemplate.lineWidth, lineCap: .round, lineJoin: .round)
                for stroke in kanji.strokes {
                    let color = stroke.id == currentIndex ? nextColor : (stroke.id < currentIndex ? doneColor : guideColor)
                    ctx.stroke(stroke.linePath.applying(scale), with: .color(color), style: line)
                }

                guard currentIndex < kanji.strokes.count else { return }
                let next = kanji.strokes[currentIndex]

                // 書く向きを示す動く玉（1.4 秒で進んで、少し休む）
                let t = timeline.date.timeIntervalSinceReferenceDate
                let phase = CGFloat(t.truncatingRemainder(dividingBy: 2.2) / 1.4)
                if phase <= 1 {
                    let p = next.point(atFraction: phase) * side
                    let r = side * 0.016
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                             with: .color(.orange.opacity(0.9 - 0.4 * phase)))
                }

                // 書き始めの番号
                let dir = (next.point(atFraction: 0.08) - next.start).normalized
                let badge = (next.start - dir * 0.055 - CGPoint(x: 0, y: 0.01)) * side
                let br = side * 0.03
                ctx.fill(Path(ellipseIn: CGRect(x: badge.x - br, y: badge.y - br, width: br * 2, height: br * 2)),
                         with: .color(.orange))
                ctx.draw(Text("\(next.number)")
                            .font(.system(size: side * 0.036, weight: .heavy, design: .rounded))
                            .foregroundColor(.white),
                         at: badge)
            }
        }
    }

    private func drawPaper(_ ctx: inout GraphicsContext, side: CGFloat) {
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        ctx.fill(Path(roundedRect: rect, cornerRadius: side * 0.02), with: .color(.white))
        ctx.stroke(Path(roundedRect: rect.insetBy(dx: 1.5, dy: 1.5), cornerRadius: side * 0.02),
                   with: .color(gridColor), lineWidth: 3)
        var cross = Path()
        cross.move(to: CGPoint(x: side / 2, y: 0))
        cross.addLine(to: CGPoint(x: side / 2, y: side))
        cross.move(to: CGPoint(x: 0, y: side / 2))
        cross.addLine(to: CGPoint(x: side, y: side / 2))
        ctx.stroke(cross, with: .color(gridColor.opacity(0.7)),
                   style: StrokeStyle(lineWidth: 1.5, dash: [side * 0.015, side * 0.012]))
    }
}
