import CoreGraphics
import Foundation

/// ペンの 1 サンプル。location はマスの一辺 = 1 の正規化座標。
struct PenSample {
    var location: CGPoint
    var time: TimeInterval
    /// 0...1。指などで筆圧が取れないときは 0
    var force: CGFloat
}

/// 判定のしきい値。実機で子どもに書いてもらいながら調整する前提でここに集約している。
enum Tuning {
    /// 速さを測る時間窓（秒）
    static let speedWindow: TimeInterval = 0.03

    /// ペンを離す直前の速さ ÷ 書いている最中の速さ がこれ以上なら「はらい」
    static let haraiSpeedRatio: CGFloat = 0.45
    /// 筆圧が抜けているときは、この比率まで「はらい」とみなす
    static let haraiSpeedRatioWithTaper: CGFloat = 0.3
    /// 最後の筆圧 ÷ 途中の筆圧 がこれ未満なら「力が抜けている」
    static let forceTaperRatio: CGFloat = 0.6
    /// 最後にこの秒数以上止まっていたら「とめ」
    static let tomeDwell: TimeInterval = 0.08

    /// はね：最後のこの長さの中で向きが急に変わったかを見る
    static let hookSearchLength: CGFloat = 0.16
    static let hookMinLength: CGFloat = 0.02
    static let hookMinAngle: CGFloat = 60 * .pi / 180
    static let hookMaxDuration: TimeInterval = 0.35

    /// 形の平均ずれ（一辺 = 1）。これ未満ならその画として受け付ける
    static let acceptDistance: CGFloat = 0.11
    static let excellentDistance: CGFloat = 0.045
    static let goodDistance: CGFloat = 0.075
}

struct EndingAnalysis {
    var detected: StrokeEnding
    var speedRatio: CGFloat
    var endSpeed: CGFloat
    var dwell: TimeInterval
    var forceTaper: CGFloat?
    var hookDirection: CGPoint?
    /// 音の大きさ用 0...1
    var intensity: Float
}

enum ShapeGrade {
    case excellent, good, fair

    var mark: String {
        switch self {
        case .excellent: "◎"
        case .good: "○"
        case .fair: "△"
        }
    }
}

struct StrokeResult {
    let strokeIndex: Int
    let shapeDistance: CGFloat
    let ending: EndingAnalysis
    let endingOK: Bool

    var shapeGrade: ShapeGrade {
        if shapeDistance < Tuning.excellentDistance { return .excellent }
        if shapeDistance < Tuning.goodDistance { return .good }
        return .fair
    }
}

enum MatchOutcome {
    case match(distance: CGFloat)
    case reversed
    case wrongOrder(Int)
    case tooShort
    case offShape
}

enum StrokeAnalyzer {

    // MARK: 速さ

    /// 各サンプルでの速さ（一辺/秒）。直前 speedWindow 秒の移動距離から求める
    static func windowedSpeeds(_ s: [PenSample], window: TimeInterval = Tuning.speedWindow) -> [CGFloat] {
        var out = [CGFloat](repeating: 0, count: s.count)
        var j = 0
        for i in s.indices where i > 0 {
            while j + 1 < i && s[i].time - s[j + 1].time >= window { j += 1 }
            let dt = s[i].time - s[j].time
            out[i] = dt > 0 ? s[i].location.distance(to: s[j].location) / CGFloat(dt) : 0
        }
        return out
    }

    // MARK: とめ・はね・はらい

    static func analyzeEnding(_ s: [PenSample]) -> EndingAnalysis {
        guard s.count >= 3 else {
            return EndingAnalysis(detected: .tome, speedRatio: 0, endSpeed: 0, dwell: 0, forceTaper: nil, hookDirection: nil, intensity: 0.3)
        }
        let pts = s.map(\.location)
        let last = s[s.count - 1]

        // 書いている最中の代表的な速さ（80 パーセンタイル）と、離す直前の速さ
        let speeds = windowedSpeeds(s)
        let sorted = speeds.dropFirst().sorted()
        let reference = max(sorted[min(sorted.count - 1, Int(CGFloat(sorted.count) * 0.8))], 0.0001)
        let endSpeed = speeds[speeds.count - 1]
        let ratio = endSpeed / reference

        // 最後に止まっていた時間
        var dwellStart = s.count - 1
        while dwellStart > 0 && s[dwellStart - 1].location.distance(to: last.location) < 0.008 { dwellStart -= 1 }
        let dwell = last.time - s[dwellStart].time

        // 筆圧の抜け（弧長で見るので、止まってから離した「とめ」は抜けにならない）
        let cum = Polyline.cumulativeLengths(pts)
        let total = cum.last ?? 0
        var taper: CGFloat?
        let forced = s.filter { $0.force > 0 }.count
        if total > 0, CGFloat(forced) > CGFloat(s.count) * 0.7 {
            var endSum: CGFloat = 0, endN: CGFloat = 0, midSum: CGFloat = 0, midN: CGFloat = 0
            for i in s.indices {
                let f = cum[i] / total
                if f >= 0.85 { endSum += s[i].force; endN += 1 }
                if f >= 0.3 && f <= 0.7 { midSum += s[i].force; midN += 1 }
            }
            if endN > 0, midN > 0, midSum > 0 { taper = (endSum / endN) / (midSum / midN) }
        }

        // はね：最後の部分で向きが急に変わり、短く素早く抜けたか
        var hookDirection: CGPoint?
        if total >= 0.2 {
            var bestAngle: CGFloat = 0
            var bestK = -1
            for k in s.indices.reversed() {
                let fromEnd = total - cum[k]
                if fromEnd < Tuning.hookMinLength { continue }
                if fromEnd > Tuning.hookSearchLength { break }
                // k より 0.05 手前の点
                var m = k
                while m > 0 && cum[k] - cum[m] < 0.05 { m -= 1 }
                guard cum[k] - cum[m] >= 0.03 else { continue }
                let a = angleBetween(pts[k] - pts[m], last.location - pts[k])
                if a > bestAngle { bestAngle = a; bestK = k }
            }
            if bestK >= 0, bestAngle > Tuning.hookMinAngle, last.time - s[bestK].time < Tuning.hookMaxDuration {
                hookDirection = (last.location - pts[bestK]).normalized
            }
        }

        let detected: StrokeEnding
        if hookDirection != nil {
            detected = .hane
        } else {
            var harai = ratio >= Tuning.haraiSpeedRatio
            if let taper, ratio >= Tuning.haraiSpeedRatioWithTaper, taper < Tuning.forceTaperRatio { harai = true }
            if dwell > Tuning.tomeDwell { harai = false }
            detected = harai ? .harai : .tome
        }

        let intensity = Float(clamp(0.35 + endSpeed / 3.0, 0.35, 1.0))
        return EndingAnalysis(detected: detected, speedRatio: ratio, endSpeed: endSpeed, dwell: dwell,
                              forceTaper: taper, hookDirection: hookDirection, intensity: intensity)
    }

    /// お手本どおりの終わり方か
    static func endingMatches(_ a: EndingAnalysis, template t: StrokeTemplate) -> Bool {
        guard a.detected == t.ending else { return false }
        if t.ending == .hane, let dir = a.hookDirection {
            // はねる向き（左上）が合っているか
            let tail = (t.end - t.point(atFraction: t.hookFraction ?? 0.9)).normalized
            return dir.dot(tail) > 0.3
        }
        return true
    }

    // MARK: 形

    static func shapeDistance(_ drawn: [CGPoint], _ template: [CGPoint]) -> CGFloat {
        let a = Polyline.resample(drawn, count: 32)
        let b = template.count == 32 ? template : Polyline.resample(template, count: 32)
        guard a.count == b.count, !a.isEmpty else { return .greatestFiniteMagnitude }
        var sum: CGFloat = 0
        for i in a.indices { sum += a[i].distance(to: b[i]) }
        return sum / CGFloat(a.count)
    }

    static func match(_ drawn: [CGPoint], expected: Int, strokes: [StrokeTemplate]) -> MatchOutcome {
        if Polyline.length(drawn) < 0.012 { return .tooShort }
        let d = shapeDistance(drawn, strokes[expected].shapeSamples)
        if d < Tuning.acceptDistance { return .match(distance: d) }
        if shapeDistance(drawn.reversed(), strokes[expected].shapeSamples) < Tuning.acceptDistance { return .reversed }
        for j in strokes.indices where j > expected {
            if shapeDistance(drawn, strokes[j].shapeSamples) < Tuning.acceptDistance { return .wrongOrder(j) }
        }
        return .offShape
    }
}

// MARK: - 書いている途中のほめポイント

struct LiveFeedback {
    let text: String
    let position: CGPoint
}

/// 1 画を書いている最中のサンプルを受け取り、「いいね」ポイントを見つけたら返す
final class LiveStrokeTracker {
    let template: StrokeTemplate
    private var samples: [PenSample] = []
    private var progress: CGFloat = 0
    private var deviationSum: CGFloat = 0
    private var maxSpeed: CGFloat = 0
    /// (進み具合, 速さ)
    private var speedTrace: [(CGFloat, CGFloat)] = []
    private var firedStart = false
    private var firedSteady = false
    private var firedOre = Set<Int>()
    private var messageCount = 0
    private let maxMessages = 2

    init(template: StrokeTemplate) { self.template = template }

    func add(_ s: PenSample) -> [LiveFeedback] {
        samples.append(s)
        let near = template.nearest(to: s.location)
        // 進み具合は後戻りせず、飛びすぎないようにする
        if near.fraction > progress && near.fraction < progress + 0.2 { progress = near.fraction }
        deviationSum += near.distance

        var speed: CGFloat = 0
        if let j = samples.lastIndex(where: { s.time - $0.time >= Tuning.speedWindow }) {
            let dt = s.time - samples[j].time
            if dt > 0 { speed = s.location.distance(to: samples[j].location) / CGFloat(dt) }
        }
        speedTrace.append((progress, speed))

        var out: [LiveFeedback] = []
        func emit(_ text: String, _ at: CGPoint) {
            guard messageCount < maxMessages else { return }
            messageCount += 1
            out.append(LiveFeedback(text: text, position: at))
        }

        let isLong = template.length > 0.15

        // 書き出し
        if !firedStart && samples.count >= 4 && isLong {
            firedStart = true
            if samples[0].location.distance(to: template.start) < 0.045 {
                emit(["かきだし いいね！", "いい スタート！"].randomElement()!, template.start)
            }
        }

        // おれ：角の手前でスピードを落としてから曲がれたか
        for (k, cf) in template.oreFractions.enumerated() where !firedOre.contains(k) && progress >= cf + 0.05 {
            firedOre.insert(k)
            let around = speedTrace.filter { $0.0 >= cf - 0.06 && $0.0 <= cf + 0.05 }.map { $0.1 }
            if let minSpeed = around.min(), maxSpeed > 0, minSpeed < maxSpeed * 0.5, near.distance < 0.06 {
                emit("カクッと おれたね！", template.point(atFraction: cf))
            }
        }

        // まっすぐ / お手本にそって書けているか
        if !firedSteady && isLong && progress >= 0.55 {
            firedSteady = true
            let mean = deviationSum / CGFloat(samples.count)
            if mean < 0.03 {
                emit(["いい せん！", "ていねいだね！", "おてほん ぴったり！"].randomElement()!, s.location)
            }
        }

        maxSpeed = max(maxSpeed, speed)
        return out
    }
}
