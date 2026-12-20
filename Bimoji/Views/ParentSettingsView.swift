import SwiftUI

/// おうちの人の画面の入口。4 ケタの暗証番号で守る（はじめての時は暗証番号を決める）
struct ParentGateView: View {
    let store: RewardStore
    @State private var unlocked = false

    init(store: RewardStore) {
        self.store = store
    }

    var body: some View {
        if unlocked {
            ParentSettingsView(store: store)
        } else {
            PINPadView(store: store) { unlocked = true }
        }
    }
}

/// 暗証番号の入力パッド
struct PINPadView: View {
    let store: RewardStore
    /// true なら（すでに番号があっても）新しい番号を決めるモードにする
    var creating = false
    let onSuccess: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var entered = ""
    @State private var firstEntry: String?
    @State private var message = ""
    @State private var shake = false

    private var settingUp: Bool { creating || store.parentPIN == nil }

    private var title: String {
        if !settingUp { return "おうちの人の 暗証番号" }
        return firstEntry == nil ? "暗証番号を きめてください（4ケタ）" : "もう一度 入れてください"
    }

    var body: some View {
        VStack(spacing: 28) {
            HStack {
                Spacer()
                Button("とじる") { dismiss() }
                    .font(.system(size: 18, weight: .bold))
            }
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(size: 44))
                .foregroundStyle(.orange)
            Text(title)
                .font(.system(size: 24, weight: .bold))
            HStack(spacing: 18) {
                ForEach(0..<4, id: \.self) { i in
                    Circle()
                        .fill(i < entered.count ? Color.orange : Color(white: 0.85))
                        .frame(width: 22, height: 22)
                }
            }
            .offset(x: shake ? -12 : 0)
            .animation(.spring(duration: 0.2, bounce: 0.8), value: shake)
            Text(message)
                .font(.system(size: 16))
                .foregroundStyle(.red)
                .frame(height: 20)

            Grid(horizontalSpacing: 18, verticalSpacing: 18) {
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["", "0", "⌫"]], id: \.self) { row in
                    GridRow {
                        ForEach(row, id: \.self) { key in
                            keyButton(key)
                        }
                    }
                }
            }
            Spacer()
        }
        .padding(28)
    }

    @ViewBuilder
    private func keyButton(_ key: String) -> some View {
        if key.isEmpty {
            Color.clear.frame(width: 80, height: 80)
        } else {
            Button {
                tap(key)
            } label: {
                Text(key)
                    .font(.system(size: 32, weight: .semibold))
                    .frame(width: 80, height: 80)
                    .background(Circle().fill(Color(white: 0.94)))
            }
            .buttonStyle(.plain)
        }
    }

    private func tap(_ key: String) {
        message = ""
        if key == "⌫" {
            if !entered.isEmpty { entered.removeLast() }
            return
        }
        guard entered.count < 4 else { return }
        entered.append(key)
        if entered.count == 4 { submit() }
    }

    private func submit() {
        let pin = entered
        entered = ""
        if settingUp {
            if let first = firstEntry {
                if first == pin {
                    store.setPIN(pin)
                    onSuccess()
                } else {
                    firstEntry = nil
                    fail("一致しませんでした。最初からやり直してください")
                }
            } else {
                firstEntry = pin
            }
        } else if store.checkPIN(pin) {
            onSuccess()
        } else {
            fail("暗証番号が ちがいます")
        }
    }

    private func fail(_ text: String) {
        message = text
        shake.toggle()
    }
}

/// おうちの人の設定：カタログ編集・けんりの解除・ポイント調整・履歴
struct ParentSettingsView: View {
    @Bindable var store: RewardStore
    @Environment(\.dismiss) private var dismiss

    @State private var editing: Reward?
    @State private var adjustAmount = 10
    @State private var changingPIN = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("いまのポイント", value: "\(store.balance) pt")
                    LabeledContent("今日もらったポイント", value: "\(store.earnedToday) pt")
                    Stepper(value: $store.dailyCap, in: 0...500, step: 10) {
                        LabeledContent("1日にもらえる上限", value: store.dailyCap == 0 ? "上限なし" : "\(store.dailyCap) pt")
                    }
                    Stepper(value: $adjustAmount, in: 1...500, step: 5) {
                        LabeledContent("手動で足し引き", value: "\(adjustAmount) pt")
                    }
                    HStack {
                        Button("＋ \(adjustAmount) pt 足す") {
                            store.adjust(by: adjustAmount, reason: "おうちの人が足した")
                        }
                        Spacer()
                        Button("− \(adjustAmount) pt 引く", role: .destructive) {
                            store.adjust(by: -adjustAmount, reason: "おうちの人が引いた")
                        }
                    }
                    .buttonStyle(.borderless)
                } header: {
                    Text("ポイント")
                } footer: {
                    Text("同じ字をくり返し書いてポイントをかせぎすぎないように、1日の上限を決められます（0 で上限なし）。")
                }

                Section {
                    if store.unusedTickets.isEmpty {
                        Text("まだ交換されたごほうびはありません").foregroundStyle(.secondary)
                    }
                    ForEach(store.unusedTickets) { ticket in
                        HStack {
                            Text("\(ticket.reward.emoji) \(ticket.reward.title)")
                            Spacer()
                            Text(ticket.purchasedAt.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(.secondary)
                            Button("解除した") { store.markUsed(ticket) }
                                .buttonStyle(.borderedProminent)
                                .tint(.orange)
                        }
                    }
                } header: {
                    Text("交換されたごほうび（まだ使っていないもの）")
                } footer: {
                    Text("YouTube などを実際に使わせたら「解除した」を押してください。子どもの画面のチケットが消えます。")
                }

                Section {
                    ForEach(store.rewards) { reward in
                        Button {
                            editing = reward
                        } label: {
                            HStack {
                                Text(reward.emoji)
                                Text(reward.title).foregroundStyle(.primary)
                                Spacer()
                                Text("\(reward.cost) pt").foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { store.rewards.remove(atOffsets: $0) }
                    .onMove { store.rewards.move(fromOffsets: $0, toOffset: $1) }

                    Button {
                        editing = Reward(emoji: "🎁", name: "", minutes: 30, cost: 30)
                    } label: {
                        Label("ごほうびを追加", systemImage: "plus.circle.fill")
                    }
                } header: {
                    Text("ごほうびカタログ")
                } footer: {
                    Text("タップで編集、左にスワイプで削除できます。")
                }

                Section("文字ごとのポイント") {
                    PointRuleRow(kanji: .ei)
                }

                Section("りれき") {
                    if store.history.isEmpty {
                        Text("まだありません").foregroundStyle(.secondary)
                    }
                    ForEach(store.history.prefix(100)) { event in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(event.title)
                                Text(event.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(event.points > 0 ? "+\(event.points)" : "\(event.points)")
                                .monospacedDigit()
                                .foregroundStyle(event.points > 0 ? .green : .red)
                        }
                    }
                }

                Section {
                    Button("暗証番号を変える") { changingPIN = true }
                }
            }
            .navigationTitle("おうちの人の設定")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    EditButton()
                }
            }
            .sheet(item: $editing) { reward in
                RewardEditor(reward: reward) { saved in
                    if let i = store.rewards.firstIndex(where: { $0.id == saved.id }) {
                        store.rewards[i] = saved
                    } else {
                        store.rewards.append(saved)
                    }
                }
            }
            .sheet(isPresented: $changingPIN) {
                ChangePINView(store: store)
            }
        }
    }
}

/// 「永」なら とめ 2pt・はね 3pt… の表
private struct PointRuleRow: View {
    let kanji: KanjiTemplate

    var body: some View {
        let rule = KanjiPointRule.rule(for: kanji.character)
        VStack(alignment: .leading, spacing: 6) {
            Text("「\(kanji.character)」 さいだい \(rule.maxPoints(for: kanji)) pt")
                .font(.headline)
            Text("とめ \(rule.ending[.tome] ?? 0) / はね \(rule.ending[.hane] ?? 0) / はらい \(rule.ending[.harai] ?? 0) pt（1画ごと）")
            Text("かたち ◎ \(rule.shapeExcellent) / ○ \(rule.shapeGood) pt（1画ごと）")
            Text("バランス（△なし）\(rule.balance) pt ・ はなまる \(rule.hanamaru) pt")
        }
        .font(.subheadline)
    }
}

/// ごほうび 1 つの編集
private struct RewardEditor: View {
    @State var reward: Reward
    let onSave: (Reward) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("絵文字", text: $reward.emoji)
                TextField("名前（例：YouTube）", text: $reward.name)
                Stepper(value: $reward.minutes, in: 5...240, step: 5) {
                    LabeledContent("時間", value: "\(reward.minutes) 分")
                }
                Stepper(value: $reward.cost, in: 5...1000, step: 5) {
                    LabeledContent("必要なポイント", value: "\(reward.cost) pt")
                }
            }
            .navigationTitle(reward.name.isEmpty ? "ごほうびを追加" : reward.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(reward)
                        dismiss()
                    }
                    .disabled(reward.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// 暗証番号の変更（今の番号 → 新しい番号を 2 回）
private struct ChangePINView: View {
    let store: RewardStore
    @Environment(\.dismiss) private var dismiss
    @State private var verified = false

    var body: some View {
        if verified {
            PINPadView(store: store, creating: true) { dismiss() }
        } else {
            PINPadView(store: store) { verified = true }
        }
    }
}
