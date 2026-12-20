import SwiftUI

/// ペンの近くにふわっと出て、少し上にのぼりながら消える「いいね」ふきだし
struct FeedbackBubbleView: View {
    let bubble: FeedbackBubble
    let side: CGFloat

    @State private var rise: CGFloat = 0

    var body: some View {
        let praise = bubble.tone == .praise
        HStack(spacing: 6) {
            Text(praise ? "👍" : "💡")
            Text(bubble.text)
                .fontWeight(.heavy)
        }
        .font(.system(size: max(20, side * 0.035), design: .rounded))
        .foregroundStyle(praise ? Color(red: 0.85, green: 0.3, blue: 0.1) : Color(red: 0.15, green: 0.35, blue: 0.7))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            Capsule()
                .fill(.white)
                .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
        )
        .overlay(Capsule().stroke(praise ? Color.orange : Color.blue.opacity(0.5), lineWidth: 2.5))
        .fixedSize()
        .position(x: clamp(bubble.position.x, 0.18, 0.82) * side,
                  y: clamp(bubble.position.y, 0.05, 0.95) * side - side * 0.07 - rise)
        .onAppear {
            withAnimation(.easeOut(duration: 1.6)) { rise = side * 0.04 }
        }
        .transition(.scale(scale: 0.5).combined(with: .opacity))
        .allowsHitTesting(false)
    }
}
