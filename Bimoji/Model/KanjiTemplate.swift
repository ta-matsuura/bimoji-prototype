import SwiftUI

/// 1画の終わり方
enum StrokeEnding: String {
    case tome, hane, harai

    var label: String {
        switch self {
        case .tome: "とめ"
        case .hane: "はね"
        case .harai: "はらい"
        }
    }
}

/// お手本を描くときの太さの変化（筆の形）
enum BrushStyle {
    case dot                       // 点：細く入って太くとめる
    case standard                  // ふつうの線（とめ / はね）
    case leftHarai(taperFrom: CGFloat) // 左はらい：途中から細くなって抜ける
    case rightHarai                // 右はらい：だんだん太くなって最後にすっと抜ける
}

/// お手本の 1 画。座標はマスの一辺を 1 とした正規化座標（左上が原点）。
struct StrokeTemplate: Identifiable {
    let id: Int            // 0 始まりの画番号
    let name: String       // 子ども向けの説明
    let ending: StrokeEnding
    let brush: BrushStyle

    /// 弧長で等間隔（約 0.002）に並んだ密な点列
    let path: [CGPoint]
    /// 形の比較用に 32 点へリサンプルしたもの
    let shapeSamples: [CGPoint]
    let length: CGFloat
    /// 「おれ」の位置（0...1 の進み具合）。書いている途中のほめポイントに使う
    let oreFractions: [CGFloat]
    /// はねの曲がり角の位置（0...1）。はねの無い画は nil
    let hookFraction: CGFloat?
    /// 最後の部分の向き（はね・はらいの向きの判定用）
    let endDirection: CGPoint
    /// 正規化座標の筆形パス（描画時に side 倍する）
    let brushPath: Path

    var number: Int { id + 1 }
    var start: CGPoint { path[0] }
    var end: CGPoint { path[path.count - 1] }

    init(id: Int, name: String, points: [CGPoint], corners: [Int] = [], hookCorner: Int? = nil,
         ending: StrokeEnding, brush: BrushStyle) {
        self.id = id
        self.name = name
        self.ending = ending
        self.brush = brush

        // 角（corners）で区切って、それぞれを Catmull-Rom でなめらかにつなぐ
        var allCorners = Set(corners)
        if let hookCorner { allCorners.insert(hookCorner) }
        let breaks = [0] + allCorners.sorted() + [points.count - 1]
        var raw: [CGPoint] = []
        var rawIndexOfControl: [Int: Int] = [0: 0]
        for k in 0..<(breaks.count - 1) {
            var seg = Polyline.catmullRom(Array(points[breaks[k]...breaks[k + 1]]), samplesPerSegment: 24)
            if !raw.isEmpty { seg.removeFirst() }
            raw.append(contentsOf: seg)
            rawIndexOfControl[breaks[k + 1]] = raw.count - 1
        }
        let cum = Polyline.cumulativeLengths(raw)
        let total = max(cum.last ?? 0, 0.0001)
        func fraction(ofControl i: Int) -> CGFloat { cum[rawIndexOfControl[i] ?? 0] / total }

        let dense = Polyline.resample(raw, count: max(8, Int(total / 0.002) + 1))
        let hook = hookCorner.map(fraction(ofControl:))
        let tailStart = dense[Int(CGFloat(dense.count - 1) * 0.9)]

        self.length = total
        self.path = dense
        self.shapeSamples = Polyline.resample(raw, count: 32)
        self.oreFractions = corners.map(fraction(ofControl:))
        self.hookFraction = hook
        self.endDirection = (dense[dense.count - 1] - tailStart).normalized
        self.brushPath = StrokeTemplate.makeBrushPath(path: dense, ending: ending, brush: brush, hookFraction: hook)
    }

    /// 進み具合 f (0...1) の位置
    func point(atFraction f: CGFloat) -> CGPoint {
        let i = Int((clamp(f, 0, 1) * CGFloat(path.count - 1)).rounded())
        return path[i]
    }

    /// 点 p に一番近いお手本上の点（進み具合と距離）
    func nearest(to p: CGPoint) -> (fraction: CGFloat, distance: CGFloat) {
        var best = 0
        var bestD = CGFloat.greatestFiniteMagnitude
        for (i, q) in path.enumerated() {
            let d = (q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)
            if d < bestD { bestD = d; best = i }
        }
        return (CGFloat(best) / CGFloat(path.count - 1), sqrt(bestD))
    }

    // MARK: - 筆形のお手本

    static let baseRadius: CGFloat = 0.03

    private static func radius(at s: CGFloat, ending: StrokeEnding, brush: BrushStyle, hookFraction: CGFloat?) -> CGFloat {
        let r = baseRadius
        switch brush {
        case .dot:
            // 細く入って、ぐっと押さえてとめる
            return r * (0.45 + 0.85 * s - (s > 0.85 ? (s - 0.85) * 1.5 : 0))
        case .rightHarai:
            if s < 0.82 { return r * (0.75 + 0.6 * s / 0.82) }
            return r * (1.35 - 1.2 * (s - 0.82) / 0.18)
        case .leftHarai(let from):
            let entry: CGFloat = s < 0.06 ? 1.0 + (0.06 - s) / 0.06 * 0.2 : 1.0
            if s < from { return r * entry }
            return r * (1.0 - 0.88 * (s - from) / (1 - from))
        case .standard:
            let entry: CGFloat = s < 0.05 ? 1.0 + (0.05 - s) / 0.05 * 0.2 : 1.0
            if ending == .hane, let h = hookFraction, s > h {
                return r * (1.1 - 0.95 * (s - h) / (1 - h))
            }
            if ending == .tome, s > 0.94 { return r * 1.12 }
            return r * entry
        }
    }

    private static func makeBrushPath(path pts: [CGPoint], ending: StrokeEnding, brush: BrushStyle, hookFraction: CGFloat?) -> Path {
        var p = Path()
        let n = pts.count
        for (i, q) in pts.enumerated() {
            let s = CGFloat(i) / CGFloat(n - 1)
            let r = max(0.002, radius(at: s, ending: ending, brush: brush, hookFraction: hookFraction))
            p.addEllipse(in: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2))
        }
        return p
    }
}

/// お手本の漢字
struct KanjiTemplate {
    let character: String
    let reading: String
    let strokes: [StrokeTemplate]

    private static func pts(_ xy: [(CGFloat, CGFloat)]) -> [CGPoint] { xy.map { CGPoint(x: $0.0, y: $0.1) } }

    /// 「永」5画（点 / 横→縦→はね / 横→左はらい / 短い左はらい / 右はらい）
    static let ei = KanjiTemplate(character: "永", reading: "えい", strokes: [
        StrokeTemplate(
            id: 0, name: "てん",
            points: pts([(0.455, 0.095), (0.49, 0.125), (0.535, 0.175)]),
            ending: .tome, brush: .dot),
        StrokeTemplate(
            id: 1, name: "よこ → たて → はね",
            points: pts([(0.33, 0.29), (0.43, 0.282), (0.545, 0.272), (0.535, 0.34), (0.535, 0.60), (0.535, 0.865), (0.445, 0.805)]),
            corners: [2], hookCorner: 5,
            ending: .hane, brush: .standard),
        StrokeTemplate(
            id: 2, name: "よこ → ひだりはらい",
            points: pts([(0.20, 0.455), (0.30, 0.445), (0.415, 0.43), (0.37, 0.52), (0.29, 0.62), (0.215, 0.69), (0.13, 0.75)]),
            corners: [2],
            ending: .harai, brush: .leftHarai(taperFrom: 0.62)),
        StrokeTemplate(
            id: 3, name: "みじかい ひだりはらい",
            points: pts([(0.775, 0.33), (0.71, 0.39), (0.645, 0.44), (0.575, 0.48)]),
            ending: .harai, brush: .leftHarai(taperFrom: 0.3)),
        StrokeTemplate(
            id: 4, name: "みぎはらい",
            points: pts([(0.575, 0.475), (0.635, 0.585), (0.71, 0.69), (0.79, 0.775), (0.885, 0.83)]),
            ending: .harai, brush: .rightHarai),
    ])
}
