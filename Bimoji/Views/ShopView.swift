import SwiftUI

/// 画面の右上に出す「⭐ 123pt」
struct PointsBadge: View {
    let balance: Int

    var body: some View {
        HStack(spacing: 6) {
            Text("⭐")
            Text("\(balance)")
                .contentTransition(.numericText())
                .monospacedDigit()
            Text("pt").font(.system(size: 16, weight: .bold, design: .rounded))
        }
        .font(.system(size: 24, weight: .heavy, design: .rounded))
        .foregroundStyle(.orange)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Capsule().fill(.white))
        .overlay(Capsule().stroke(Color.orange.opacity(0.5), lineWidth: 2))
        .animation(.spring(duration: 0.4), value: balance)
    }
}

/// ごほうびの おみせ。カタログから選んでポイントで「かう」
struct ShopView: View {
    let store: RewardStore
    @Environment(\.dismiss) private var dismiss

    @State private var confirming: Reward?
    @State private var bought: RewardTicket?
    @State private var showingParent = false
    private let coin = CoinPlayer.shared

    private let columns = [GridItem(.adaptive(minimum: 230), spacing: 20)]

    init(store: RewardStore) {
        self.store = store
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    HStack {
                        Spacer()
                        PointsBadge(balance: store.balance)
                        Spacer()
                    }

                    LazyVGrid(columns: columns, spacing: 20) {
                        ForEach(store.rewards) { reward in
                            RewardCard(reward: reward, balance: store.balance) {
                                confirming = reward
                            }
                        }
                    }

                    if !store.unusedTickets.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("もっている けんり")
                                .font(.system(size: 24, weight: .heavy, design: .rounded))
                            Text("おうちの人に みせて、つかわせて もらおう")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(.secondary)
                            ForEach(store.unusedTickets) { ticket in
                                TicketRow(ticket: ticket)
                            }
                        }
                    }
                }
                .padding(28)
            }
            .background(Color(red: 1.0, green: 0.97, blue: 0.9).ignoresSafeArea())
            .navigationTitle("ごほうびの おみせ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("とじる") { dismiss() }
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingParent = true
                    } label: {
                        Label("おうちの人", systemImage: "lock.fill")
                    }
                }
            }
            .alert(item: $confirming) { reward in
                Alert(
                    title: Text("\(reward.emoji) \(reward.title)"),
                    message: Text("\(reward.cost)ポイントで こうかんする？"),
                    primaryButton: .default(Text("こうかんする")) { buy(reward) },
                    secondaryButton: .cancel(Text("やめる"))
                )
            }
            .overlay {
                if let bought {
                    PurchaseCelebration(ticket: bought) {
                        withAnimation { self.bought = nil }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .animation(.spring(duration: 0.4), value: bought)
            .sheet(isPresented: $showingParent) {
                ParentGateView(store: store)
            }
        }
    }

    private func buy(_ reward: Reward) {
        guard let ticket = store.buy(reward) else { return }
        coin.play()
        bought = ticket
    }
}

/// カタログの 1 つ分のカード
private struct RewardCard: View {
    let reward: Reward
    let balance: Int
    let onBuy: () -> Void

    private var affordable: Bool { balance >= reward.cost }

    var body: some View {
        VStack(spacing: 10) {
            Text(reward.emoji).font(.system(size: 64))
            Text(reward.name)
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(reward.minutes)ぷん")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
            Button(action: onBuy) {
                Text("⭐ \(reward.cost)pt")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .disabled(!affordable)

            Text(affordable ? "こうかん できるよ！" : "あと \(reward.cost - balance)pt")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(affordable ? .green : .secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 24).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(affordable ? Color.orange : Color(white: 0.85), lineWidth: 3))
        .opacity(affordable ? 1 : 0.7)
    }
}

struct TicketRow: View {
    let ticket: RewardTicket

    var body: some View {
        HStack(spacing: 14) {
            Text(ticket.reward.emoji).font(.system(size: 36))
            VStack(alignment: .leading, spacing: 2) {
                Text(ticket.reward.title)
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                Text(ticket.purchasedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 14, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("🎟️").font(.system(size: 30))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.yellow.opacity(0.18)))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.orange, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
    }
}

/// 買ったときの「チャリーン！」画面
private struct PurchaseCelebration: View {
    let ticket: RewardTicket
    let onClose: () -> Void
    @State private var pop = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.3).ignoresSafeArea()
                .onTapGesture(perform: onClose)
            VStack(spacing: 16) {
                Text("🪙")
                    .font(.system(size: 80))
                    .rotationEffect(.degrees(pop ? 360 : 0))
                    .scaleEffect(pop ? 1 : 0.3)
                Text("チャリーン！")
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .foregroundStyle(.orange)
                Text("\(ticket.reward.emoji) \(ticket.reward.title) の\nけんりを ゲット！")
                    .multilineTextAlignment(.center)
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                Text("おうちの人に みせてね")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Button(action: onClose) {
                    Text("やったー！")
                        .font(.system(size: 24, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 24)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            }
            .padding(36)
            .background(RoundedRectangle(cornerRadius: 32).fill(.white))
            .shadow(radius: 20)
        }
        .onAppear {
            withAnimation(.spring(duration: 0.7, bounce: 0.4)) { pop = true }
        }
    }
}
