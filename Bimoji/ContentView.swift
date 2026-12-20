import SwiftUI

struct ContentView: View {
    @State private var session = PracticeSession()

    var body: some View {
        GeometryReader { geo in
            let side = max(200, min(geo.size.width - 48, geo.size.height - 230))
            VStack(spacing: 16) {
                header
                StrokeProgressBar(session: session)

                ZStack {
                    GuideKanjiView(kanji: session.kanji, currentIndex: session.currentIndex, showGuide: session.showGuide)
                    PencilCanvasView(session: session, allowFinger: session.allowFinger, side: side)
                    ForEach(session.bubbles) { bubble in
                        FeedbackBubbleView(bubble: bubble, side: side)
                    }
                }
                .frame(width: side, height: side)
                .onAppear { session.canvasSide = side }
                .onChange(of: side) { _, newSide in session.canvasSide = newSide }

                controls
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 12)
        }
        .background(Color(red: 1.0, green: 0.97, blue: 0.9).ignoresSafeArea())
        .overlay {
            if session.isComplete {
                CompletionView(session: session)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.spring(duration: 0.4), value: session.isComplete)
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text("「\(session.kanji.character)」を かこう")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
            Text(session.guidance)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.orange)
                .contentTransition(.opacity)
                .animation(.easeInOut, value: session.guidance)
        }
    }

    private var controls: some View {
        HStack(spacing: 16) {
            Button {
                session.undoLastStroke()
            } label: {
                Label("ひとつ もどす", systemImage: "arrow.uturn.backward")
            }
            .disabled(session.currentIndex == 0)

            Button(role: .destructive) {
                session.reset()
            } label: {
                Label("ぜんぶ けす", systemImage: "trash")
            }

            Toggle(isOn: $session.showGuide) {
                Label("おてほん", systemImage: "eye")
            }
            .toggleStyle(.button)

            Toggle(isOn: $session.allowFinger) {
                Label("ゆびでも かく", systemImage: "hand.point.up.left")
            }
            .toggleStyle(.button)
        }
        .font(.system(size: 18, weight: .bold, design: .rounded))
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}

/// 上部の「1 2 3 4 5」画の進み具合
struct StrokeProgressBar: View {
    let session: PracticeSession

    var body: some View {
        HStack(spacing: 12) {
            ForEach(session.kanji.strokes) { stroke in
                let result = session.results[stroke.id]
                let isCurrent = stroke.id == session.currentIndex
                VStack(spacing: 2) {
                    Text("\(stroke.number)")
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(result != nil ? Color.green : (isCurrent ? Color.orange : Color(white: 0.85))))
                        .foregroundStyle(.white)
                    Text(result.map { $0.endingOK ? "\(stroke.ending.label)◎" : "\(stroke.ending.label)△" } ?? stroke.ending.label)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(isCurrent ? .orange : .secondary)
                }
                .scaleEffect(isCurrent ? 1.12 : 1)
                .animation(.spring(duration: 0.3), value: isCurrent)
            }
        }
    }
}

/// 5 画ぜんぶ書けたときのまとめ
struct CompletionView: View {
    let session: PracticeSession

    private var goodCount: Int {
        session.results.compactMap { $0 }.reduce(0) { $0 + ($1.endingOK ? 1 : 0) + ($1.shapeGrade != .fair ? 1 : 0) }
    }

    var body: some View {
        let total = session.kanji.strokes.count * 2
        let perfect = goodCount == total
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: 18) {
                Text(perfect ? "💮" : "🌟")
                    .font(.system(size: 90))
                Text(perfect ? "はなまる！" : "よく かけたね！")
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .foregroundStyle(.orange)
                Text("いいところ \(goodCount) / \(total)")
                    .font(.system(size: 22, weight: .bold, design: .rounded))

                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                    GridRow {
                        Text("")
                        Text("かたち").bold()
                        Text("おわりかた").bold()
                    }
                    ForEach(session.kanji.strokes) { stroke in
                        if let r = session.results[stroke.id] {
                            GridRow {
                                Text("\(stroke.number). \(stroke.name)")
                                Text(r.shapeGrade.mark)
                                Text("\(stroke.ending.label) \(r.endingOK ? "◎" : "△")")
                            }
                        }
                    }
                }
                .font(.system(size: 20, design: .rounded))

                Button {
                    session.reset()
                } label: {
                    Text("もういちど かく")
                        .font(.system(size: 24, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 24)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            }
            .padding(36)
            .background(RoundedRectangle(cornerRadius: 32).fill(.white))
            .shadow(radius: 20)
        }
    }
}

#Preview {
    ContentView()
}
