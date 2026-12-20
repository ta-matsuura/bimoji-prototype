import Observation
import SwiftUI

struct FeedbackBubble: Identifiable {
    enum Tone { case praise, advice }
    let id = UUID()
    let text: String
    /// 正規化座標（マスの一辺 = 1）
    let position: CGPoint
    let tone: Tone
}

@MainActor
@Observable
final class PracticeSession {
    let kanji: KanjiTemplate = .ei

    private(set) var currentIndex = 0
    private(set) var results: [StrokeResult?]
    private(set) var bubbles: [FeedbackBubble] = []
    private(set) var guidance = ""
    var showGuide = true
    var allowFinger = false
    /// マスの一辺（pt）。View から設定する
    var canvasSide: CGFloat = 1

    var isComplete: Bool { currentIndex >= kanji.strokes.count }
    var currentStroke: StrokeTemplate? { isComplete ? nil : kanji.strokes[currentIndex] }

    @ObservationIgnored let canvasController = CanvasController()
    @ObservationIgnored private let swoosh = SwooshPlayer()
    @ObservationIgnored private var tracker: LiveStrokeTracker?
    @ObservationIgnored private var samples: [PenSample] = []
    @ObservationIgnored private var strokeStartDate = Date()
    @ObservationIgnored private var acceptedStrokeDates: [Date] = []

    init() {
        results = Array(repeating: nil, count: KanjiTemplate.ei.strokes.count)
        updateGuidance()
    }

    // MARK: - ペン入力

    private func normalized(_ s: PenSample) -> PenSample {
        let side = max(canvasSide, 1)
        return PenSample(location: s.location / side, time: s.time, force: s.force)
    }

    func strokeBegan(_ sample: PenSample) {
        guard let stroke = currentStroke else { return }
        strokeStartDate = Date()
        tracker = LiveStrokeTracker(template: stroke)
        samples = []
        feed([sample])
    }

    func strokeMoved(_ newSamples: [PenSample]) {
        guard tracker != nil else { return }
        feed(newSamples)
    }

    func strokeEnded(_ lastSamples: [PenSample]) {
        guard tracker != nil else { return }
        feed(lastSamples)
        tracker = nil
        finishStroke()
    }

    func strokeCancelled() {
        tracker = nil
        samples = []
    }

    private func feed(_ raw: [PenSample]) {
        for r in raw {
            let s = normalized(r)
            // 同じ時刻の重複サンプルは捨てる
            if let last = samples.last, s.time <= last.time { continue }
            samples.append(s)
            for f in tracker?.add(s) ?? [] {
                addBubble(f.text, at: f.position, tone: .praise)
            }
        }
    }

    // MARK: - 1 画の判定

    private func finishStroke() {
        guard let template = currentStroke, !samples.isEmpty else { return }

        // まず「はらい」の音。ペンを抜いた瞬間に鳴らしたいので、ほかの判定より先にやる
        let ending = StrokeAnalyzer.analyzeEnding(samples)
        if template.ending == .harai && ending.detected == .harai {
            swoosh.play(intensity: ending.intensity)
        }

        let points = samples.map(\.location)
        let endPoint = points[points.count - 1]
        let center = points.reduce(CGPoint.zero, +) / CGFloat(points.count)

        switch StrokeAnalyzer.match(points, expected: currentIndex, strokes: kanji.strokes) {
        case .tooShort:
            canvasController.remove(strokeStartedAt: strokeStartDate)

        case .reversed:
            addBubble("かく むきが はんたいだよ", at: center, tone: .advice)
            canvasController.reject(strokeStartedAt: strokeStartDate)

        case .wrongOrder(let j):
            addBubble("かきじゅんに ちゅうい！ いまは \(template.number)かくめ（\(j + 1)かくめは あとで）", at: center, tone: .advice)
            canvasController.reject(strokeStartedAt: strokeStartDate)

        case .offShape:
            addBubble("おしい！ おてほんの うえを なぞってみよう", at: center, tone: .advice)
            canvasController.reject(strokeStartedAt: strokeStartDate)

        case .match(let distance):
            let ok = StrokeAnalyzer.endingMatches(ending, template: template)
            let result = StrokeResult(strokeIndex: currentIndex, shapeDistance: distance, ending: ending, endingOK: ok)
            results[currentIndex] = result
            acceptedStrokeDates.append(strokeStartDate)

            addBubble(endingMessage(template: template, analysis: ending, ok: ok), at: endPoint, tone: ok ? .praise : .advice)
            if result.shapeGrade == .excellent {
                addBubble("かたち ばっちり！", at: template.point(atFraction: 0.5) + CGPoint(x: 0.08, y: 0), tone: .praise)
            }

            currentIndex += 1
            updateGuidance()
        }
    }

    private func endingMessage(template: StrokeTemplate, analysis: EndingAnalysis, ok: Bool) -> String {
        switch (template.ending, ok) {
        case (.tome, true): return ["しっかり とめ！", "ピタッと とまったね！"].randomElement()!
        case (.hane, true): return ["ピンと はねた！", "はね、ばっちり！"].randomElement()!
        case (.harai, true): return ["きれいな はらい！", "スーッと はらえたね！"].randomElement()!
        case (.tome, false):
            return analysis.detected == .hane ? "はねないで とめよう" : "さいごは ピタッと とめよう"
        case (.hane, false):
            return analysis.detected == .hane ? "はねる むきは ひだりうえだよ" : "さいごは ピンと はねよう"
        case (.harai, false):
            return "さいごは ちからを ぬいて スーッと はらおう"
        }
    }

    private func updateGuidance() {
        if let s = currentStroke {
            guidance = "\(s.number)かくめ：\(s.name)（\(s.ending.label)）"
        } else {
            guidance = "できた！"
        }
    }

    // MARK: - ふきだし

    private func addBubble(_ text: String, at position: CGPoint, tone: FeedbackBubble.Tone) {
        let bubble = FeedbackBubble(text: text, position: position, tone: tone)
        withAnimation(.spring(duration: 0.3)) {
            bubbles.append(bubble)
            if bubbles.count > 4 { bubbles.removeFirst(bubbles.count - 4) }
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(tone == .advice ? 2.4 : 1.6))
            withAnimation(.easeOut(duration: 0.3)) {
                self?.bubbles.removeAll { $0.id == bubble.id }
            }
        }
    }

    // MARK: - ボタン

    func undoLastStroke() {
        guard currentIndex > 0, let date = acceptedStrokeDates.popLast() else { return }
        canvasController.remove(strokeStartedAt: date)
        currentIndex -= 1
        results[currentIndex] = nil
        updateGuidance()
    }

    func reset() {
        canvasController.clear()
        currentIndex = 0
        results = Array(repeating: nil, count: kanji.strokes.count)
        acceptedStrokeDates = []
        bubbles = []
        tracker = nil
        samples = []
        updateGuidance()
    }
}
