import Foundation

/// 文字ごとの「何ができたら何ポイント」の表。
/// 文字によってむずかしいところが違うので、とめ・はね・はらい・かたち・バランスの配点を文字ごとに決める。
struct KanjiPointRule {
    /// 終わり方（とめ・はね・はらい）が上手にできた 1 画あたりのポイント
    let ending: [StrokeEnding: Int]
    /// 1 画の形が ◎ / ○ のときのポイント
    let shapeExcellent: Int
    let shapeGood: Int
    /// 全部の画が ○ 以上（△ が 1 つも無い）＝ 全体のバランスがとれているときのボーナス
    let balance: Int
    /// 全部 ◎ ＆ 終わり方も全部できた「はなまる」のボーナス
    let hanamaru: Int

    /// 「永」：はらいが 3 つあるので はらい は少し控えめ、1 つしかない はね を高めにする
    static let ei = KanjiPointRule(
        ending: [.tome: 2, .hane: 3, .harai: 2],
        shapeExcellent: 2,
        shapeGood: 1,
        balance: 3,
        hanamaru: 5
    )

    /// 文字ごとの表。まだ表の無い文字は「永」と同じ配点にする
    static func rule(for character: String) -> KanjiPointRule {
        switch character {
        case "永": .ei
        default: .ei
        }
    }

    /// その文字で取れる最大ポイント
    func maxPoints(for kanji: KanjiTemplate) -> Int {
        kanji.strokes.reduce(0) { $0 + (ending[$1.ending] ?? 0) + shapeExcellent } + balance + hanamaru
    }

    /// 書き終わった結果からポイントの内訳を計算する
    func score(kanji: KanjiTemplate, results: [StrokeResult?]) -> PointBreakdown {
        var lines: [PointBreakdown.Line] = []

        // とめ・はね・はらい（種類ごとにまとめる）
        for kind in [StrokeEnding.tome, .hane, .harai] {
            let strokes = kanji.strokes.filter { $0.ending == kind }
            guard !strokes.isEmpty else { continue }
            let ok = strokes.filter { results[$0.id]?.endingOK == true }.count
            let per = ending[kind] ?? 0
            lines.append(.init(label: "\(kind.label) \(ok)/\(strokes.count)", points: ok * per))
        }

        // かたち
        let grades = kanji.strokes.compactMap { results[$0.id]?.shapeGrade }
        let excellent = grades.filter { $0 == .excellent }.count
        let good = grades.filter { $0 == .good }.count
        lines.append(.init(label: "かたち ◎\(excellent) ○\(good)", points: excellent * shapeExcellent + good * shapeGood))

        // バランス
        let allWritten = grades.count == kanji.strokes.count
        if allWritten && !grades.contains(.fair) {
            lines.append(.init(label: "ぜんたいの バランス", points: balance))
        }

        // はなまる
        let allEndingsOK = kanji.strokes.allSatisfy { results[$0.id]?.endingOK == true }
        if allWritten && excellent == grades.count && allEndingsOK {
            lines.append(.init(label: "はなまる ボーナス", points: hanamaru))
        }

        return PointBreakdown(lines: lines)
    }
}

struct PointBreakdown {
    struct Line: Identifiable {
        let id = UUID()
        let label: String
        let points: Int
    }
    let lines: [Line]
    var total: Int { lines.reduce(0) { $0 + $1.points } }
}
