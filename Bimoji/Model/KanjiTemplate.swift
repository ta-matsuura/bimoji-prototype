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

/// お手本の 1 画。座標はマスの一辺を 1 とした正規化座標（左上が原点）。
struct StrokeTemplate: Identifiable {
    let id: Int            // 0 始まりの画番号
    let name: String       // 子ども向けの説明
    let ending: StrokeEnding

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
    /// 正規化座標の中心線（描画時に side 倍して、均一な太さで線を引く）
    let linePath: Path

    var number: Int { id + 1 }
    var start: CGPoint { path[0] }
    var end: CGPoint { path[path.count - 1] }

    init(id: Int, name: String, points: [CGPoint], corners: [Int] = [], hookCorner: Int? = nil,
         ending: StrokeEnding) {
        self.id = id
        self.name = name
        self.ending = ending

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
        var line = Path()
        line.addLines(dense)
        self.linePath = line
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

    // MARK: - 鉛筆の線のお手本

    /// お手本の線の太さ（マスの一辺に対する割合）。鉛筆の字のように、どこでも同じ太さで描く
    static let lineWidth: CGFloat = 0.036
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
            ending: .tome),
        StrokeTemplate(
            id: 1, name: "よこ → たて → はね",
            points: pts([(0.33, 0.29), (0.43, 0.282), (0.545, 0.272), (0.535, 0.34), (0.535, 0.60), (0.535, 0.865), (0.445, 0.805)]),
            corners: [2], hookCorner: 5,
            ending: .hane),
        StrokeTemplate(
            id: 2, name: "よこ → ひだりはらい",
            points: pts([(0.20, 0.455), (0.30, 0.445), (0.415, 0.43), (0.37, 0.52), (0.29, 0.62), (0.215, 0.69), (0.13, 0.75)]),
            corners: [2],
            ending: .harai),
        StrokeTemplate(
            id: 3, name: "みじかい ひだりはらい",
            points: pts([(0.775, 0.33), (0.71, 0.39), (0.645, 0.44), (0.575, 0.48)]),
            ending: .harai),
        StrokeTemplate(
            id: 4, name: "みぎはらい",
            points: pts([(0.575, 0.475), (0.635, 0.585), (0.71, 0.69), (0.79, 0.775), (0.885, 0.83)]),
            ending: .harai),
    ])
}
