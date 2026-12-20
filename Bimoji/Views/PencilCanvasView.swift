import PencilKit
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// 書いている最中の生のタッチ（位置・時刻・筆圧）を受け取るための「見ているだけ」のジェスチャー。
/// PKCanvasView の描画は邪魔せず、ペンを離した瞬間（touchesEnded）をすぐに知ることができる。
final class StrokeObserverGestureRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var acceptsFinger = false
    var onBegan: (@MainActor (PenSample) -> Void)?
    var onMoved: (@MainActor ([PenSample]) -> Void)?
    var onEnded: (@MainActor ([PenSample]) -> Void)?
    var onCancelled: (@MainActor () -> Void)?

    private weak var trackedTouch: UITouch?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    private func accepts(_ touch: UITouch) -> Bool {
        touch.type == .pencil || (acceptsFinger && touch.type == .direct)
    }

    private func samples(for touch: UITouch, event: UIEvent?) -> [PenSample] {
        let touches = event?.coalescedTouches(for: touch) ?? [touch]
        return touches.map { t in
            let force: CGFloat = t.maximumPossibleForce > 0 ? t.force / t.maximumPossibleForce : 0
            return PenSample(location: t.preciseLocation(in: view), time: t.timestamp, force: force)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        // 手のひらや（ペン専用モードの）指は無視する。failed にはしないので、そのあとのペンはちゃんと拾える
        guard trackedTouch == nil, let touch = touches.first(where: accepts) else {
            for t in touches where t !== trackedTouch { ignore(t, for: event) }
            return
        }
        for t in touches where t !== touch { ignore(t, for: event) }
        trackedTouch = touch
        if let first = samples(for: touch, event: event).first { onBegan?(first) }
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        onMoved?(samples(for: touch, event: event))
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        onEnded?(samples(for: touch, event: event))
        trackedTouch = nil
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        onCancelled?()
        trackedTouch = nil
        state = .cancelled
    }

    override func reset() {
        super.reset()
        trackedTouch = nil
    }
}

/// PKCanvasView の中身（ストローク）をセッション側から操作するための窓口
@MainActor
final class CanvasController {
    weak var canvasView: PKCanvasView?

    func clear() {
        canvasView?.drawing = PKDrawing()
    }

    /// 書き始めの時刻がいちばん近いストロークを探す（PencilKit がストロークを確定するタイミングとずれても大丈夫なように）
    private func strokeIndex(startedAt date: Date) -> Int? {
        guard let strokes = canvasView?.drawing.strokes, !strokes.isEmpty else { return nil }
        let best = strokes.indices.min { a, b in
            abs(strokes[a].path.creationDate.timeIntervalSince(date)) < abs(strokes[b].path.creationDate.timeIntervalSince(date))
        }
        guard let best, abs(strokes[best].path.creationDate.timeIntervalSince(date)) < 1.0 else { return nil }
        return best
    }

    /// まちがえた画をうすい赤にしてから消す
    func reject(strokeStartedAt date: Date) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            if let canvas = canvasView, let i = strokeIndex(startedAt: date) {
                var drawing = canvas.drawing
                drawing.strokes[i].ink = PKInk(.monoline, color: UIColor.systemRed.withAlphaComponent(0.35))
                canvas.drawing = drawing
            }
            try? await Task.sleep(for: .milliseconds(700))
            remove(strokeStartedAt: date)
        }
    }

    func remove(strokeStartedAt date: Date) {
        guard let canvas = canvasView, let i = strokeIndex(startedAt: date) else { return }
        var drawing = canvas.drawing
        drawing.strokes.remove(at: i)
        canvas.drawing = drawing
    }
}

struct PencilCanvasView: UIViewRepresentable {
    let session: PracticeSession
    let allowFinger: Bool
    let side: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var observer: StrokeObserverGestureRecognizer?
    }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.overrideUserInterfaceStyle = .light   // ダークモードでインクの色が反転しないように

        let session = self.session
        let observer = StrokeObserverGestureRecognizer(target: nil, action: nil)
        observer.onBegan = { [weak session] s in session?.strokeBegan(s) }
        observer.onMoved = { [weak session] s in session?.strokeMoved(s) }
        observer.onEnded = { [weak session] s in session?.strokeEnded(s) }
        observer.onCancelled = { [weak session] in session?.strokeCancelled() }
        canvas.addGestureRecognizer(observer)
        context.coordinator.observer = observer

        session.canvasController.canvasView = canvas
        apply(to: canvas, context: context)
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        apply(to: canvas, context: context)
    }

    private func apply(to canvas: PKCanvasView, context: Context) {
        canvas.drawingPolicy = allowFinger ? .anyInput : .pencilOnly
        context.coordinator.observer?.acceptsFinger = allowFinger
        // 鉛筆で書いた字のように、筆圧や速さで太さが変わらない線（monoline）を鉛筆の芯の色で引く。
        // （.pencil インクは傾けると太く塗りつぶすので、書き取りには使わない）
        // 太さはお手本の線より少し細くして、お手本の上をなぞったときに収まるようにする
        let ink = PKInkingTool.InkType.monoline
        let width = clamp(side * 0.03, ink.validWidthRange.lowerBound, ink.validWidthRange.upperBound)
        canvas.tool = PKInkingTool(ink, color: UIColor(red: 0.24, green: 0.24, blue: 0.27, alpha: 1), width: width)
    }
}
