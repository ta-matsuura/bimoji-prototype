import CoreGraphics

// 判定ロジックはすべて「マスの一辺 = 1」に正規化した座標で計算する。
// こうしておくと iPad の画面サイズや向きが変わってもしきい値をそのまま使える。

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
    static func / (a: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: a.x / k, y: a.y / k) }

    func distance(to p: CGPoint) -> CGFloat { hypot(x - p.x, y - p.y) }
    var length: CGFloat { hypot(x, y) }

    var normalized: CGPoint {
        let l = length
        return l > 0 ? CGPoint(x: x / l, y: y / l) : .zero
    }

    func dot(_ p: CGPoint) -> CGFloat { x * p.x + y * p.y }

    static func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}

/// 2 つのベクトルのなす角（ラジアン, 0...π）
func angleBetween(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let la = a.length, lb = b.length
    guard la > 0, lb > 0 else { return 0 }
    let c = max(-1, min(1, a.dot(b) / (la * lb)))
    return acos(c)
}

func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(max(v, lo), hi) }

enum Polyline {
    static func length(_ pts: [CGPoint]) -> CGFloat {
        guard pts.count > 1 else { return 0 }
        var l: CGFloat = 0
        for i in 1..<pts.count { l += pts[i].distance(to: pts[i - 1]) }
        return l
    }

    static func cumulativeLengths(_ pts: [CGPoint]) -> [CGFloat] {
        var out = [CGFloat](repeating: 0, count: pts.count)
        guard pts.count > 1 else { return out }
        for i in 1..<pts.count { out[i] = out[i - 1] + pts[i].distance(to: pts[i - 1]) }
        return out
    }

    /// 弧長で等間隔に n 点へリサンプルする
    static func resample(_ pts: [CGPoint], count n: Int) -> [CGPoint] {
        guard let first = pts.first, n > 1 else { return pts }
        let total = length(pts)
        guard total > 0 else { return Array(repeating: first, count: n) }
        let step = total / CGFloat(n - 1)
        var out: [CGPoint] = [first]
        out.reserveCapacity(n)
        var acc: CGFloat = 0
        var prev = first
        var i = 1
        while i < pts.count && out.count < n {
            let cur = pts[i]
            let d = prev.distance(to: cur)
            if d > 0 && acc + d >= step {
                let t = (step - acc) / d
                let q = CGPoint.lerp(prev, cur, t)
                out.append(q)
                prev = q
                acc = 0
            } else {
                acc += d
                prev = cur
                i += 1
            }
        }
        while out.count < n { out.append(pts[pts.count - 1]) }
        return out
    }

    /// Catmull-Rom で滑らかにつないだ点列（closedではない）
    static func catmullRom(_ p: [CGPoint], samplesPerSegment: Int) -> [CGPoint] {
        guard p.count > 2 else { return p }
        var out: [CGPoint] = []
        for i in 0..<(p.count - 1) {
            let p0 = i > 0 ? p[i - 1] : p[i]
            let p1 = p[i]
            let p2 = p[i + 1]
            let p3 = i + 2 < p.count ? p[i + 2] : p[i + 1]
            for s in 0..<samplesPerSegment {
                let t = CGFloat(s) / CGFloat(samplesPerSegment)
                let t2 = t * t, t3 = t2 * t
                let x = 0.5 * ((2 * p1.x) + (-p0.x + p2.x) * t + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 + (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3)
                let y = 0.5 * ((2 * p1.y) + (-p0.y + p2.y) * t + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 + (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3)
                out.append(CGPoint(x: x, y: y))
            }
        }
        out.append(p[p.count - 1])
        return out
    }
}
