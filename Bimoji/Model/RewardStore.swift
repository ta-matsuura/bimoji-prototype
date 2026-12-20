import Foundation
import Observation

/// カタログに並ぶ「ごほうび」（例：YouTube 30ぷん = 50pt）。おうちの人が編集する
struct Reward: Identifiable, Codable, Hashable {
    var id = UUID()
    var emoji: String
    var name: String
    var minutes: Int
    var cost: Int

    var title: String { "\(name) \(minutes)ぷん" }
}

/// ごほうびを買ってもらった「けんり」。おうちの人が解除したら used にする
struct RewardTicket: Identifiable, Codable, Hashable {
    var id = UUID()
    var reward: Reward
    var purchasedAt: Date
    var usedAt: Date?
}

/// ポイントの出入りの記録
struct PointEvent: Identifiable, Codable, Hashable {
    enum Kind: String, Codable { case earned, purchase, adjust }
    var id = UUID()
    var date: Date
    var kind: Kind
    var title: String
    /// 増えたら +、減ったら −
    var points: Int
}

/// 書き終わったときに実際にもらえたポイント
struct AwardResult {
    let breakdown: PointBreakdown
    /// 1日の上限で削られたあとの、実際に入ったポイント
    let granted: Int
    var capped: Bool { granted < breakdown.total }
}

/// ポイント・カタログ・けんり・履歴をまとめて持ち、UserDefaults に保存する
@MainActor
@Observable
final class RewardStore {
    private struct Saved: Codable {
        var balance: Int
        var rewards: [Reward]
        var tickets: [RewardTicket]
        var history: [PointEvent]
        var dailyCap: Int
        var parentPIN: String?
    }

    private(set) var balance = 0
    var rewards: [Reward] = [] { didSet { save() } }
    private(set) var tickets: [RewardTicket] = []
    private(set) var history: [PointEvent] = []
    /// 1日にもらえるポイントの上限。0 なら上限なし
    var dailyCap = 50 { didSet { save() } }
    private(set) var parentPIN: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key = "bimoji.rewards.v1"
    @ObservationIgnored private var loading = false

    static let defaultRewards: [Reward] = [
        Reward(emoji: "📺", name: "YouTube", minutes: 30, cost: 50),
        Reward(emoji: "🎮", name: "ロブロックス", minutes: 60, cost: 30),
    ]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    // MARK: - ポイント

    var unusedTickets: [RewardTicket] { tickets.filter { $0.usedAt == nil } }

    /// 今日もらったポイント（手動の調整は含めない）
    var earnedToday: Int {
        let cal = Calendar.current
        return history.filter { $0.kind == .earned && cal.isDateInToday($0.date) }.reduce(0) { $0 + $1.points }
    }

    /// 今日あと何ポイントもらえるか（上限なしなら nil）
    var remainingToday: Int? {
        dailyCap > 0 ? max(0, dailyCap - earnedToday) : nil
    }

    /// 1文字書き終わったときに呼ぶ
    func award(_ breakdown: PointBreakdown, character: String) -> AwardResult {
        let granted = min(breakdown.total, remainingToday ?? breakdown.total)
        if granted > 0 {
            balance += granted
            record(.earned, "「\(character)」を かいた", granted)
        }
        return AwardResult(breakdown: breakdown, granted: granted)
    }

    func canBuy(_ reward: Reward) -> Bool { balance >= reward.cost }

    /// ごほうびを買う。ポイントが足りなければ nil
    @discardableResult
    func buy(_ reward: Reward) -> RewardTicket? {
        guard canBuy(reward) else { return nil }
        balance -= reward.cost
        let ticket = RewardTicket(reward: reward, purchasedAt: Date())
        tickets.insert(ticket, at: 0)
        record(.purchase, "\(reward.emoji) \(reward.title) と こうかん", -reward.cost)
        return ticket
    }

    // MARK: - おうちの人

    func markUsed(_ ticket: RewardTicket) {
        guard let i = tickets.firstIndex(where: { $0.id == ticket.id }) else { return }
        tickets[i].usedAt = Date()
        save()
    }

    /// ポイントを手で足し引きする（マイナスにはならない）
    func adjust(by delta: Int, reason: String) {
        let applied = max(delta, -balance)
        guard applied != 0 else { return }
        balance += applied
        record(.adjust, reason, applied)
    }

    func setPIN(_ pin: String) {
        parentPIN = pin
        save()
    }

    func checkPIN(_ pin: String) -> Bool { pin == parentPIN }

    // MARK: - 保存

    private func record(_ kind: PointEvent.Kind, _ title: String, _ points: Int) {
        history.insert(PointEvent(date: Date(), kind: kind, title: title, points: points), at: 0)
        if history.count > 500 { history.removeLast(history.count - 500) }
        save()
    }

    private func load() {
        loading = true
        defer { loading = false }
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else {
            rewards = Self.defaultRewards
            return
        }
        balance = saved.balance
        rewards = saved.rewards
        tickets = saved.tickets
        history = saved.history
        dailyCap = saved.dailyCap
        parentPIN = saved.parentPIN
    }

    private func save() {
        guard !loading else { return }
        let saved = Saved(balance: balance, rewards: rewards, tickets: tickets, history: history,
                          dailyCap: dailyCap, parentPIN: parentPIN)
        if let data = try? JSONEncoder().encode(saved) {
            defaults.set(data, forKey: key)
        }
    }
}
