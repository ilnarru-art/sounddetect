import SwiftUI

struct LiveView: View {
    @ObservedObject var vm: CheckViewModel
    @ObservedObject var store: FeedbackStore

    private func windowColor(_ p: Double) -> Color {
        if p >= 0.5 { return Color(red: 1.0, green: 0.35, blue: 0.4) }
        return Color.green
    }

    var body: some View {
        let recent = Array(vm.liveScores.suffix(6))
        let mean = recent.isEmpty ? 0.0 : recent.reduce(0, +) / Double(recent.count)
        let verdict = Verdict(score: mean, threshold: store.threshold)
        return VStack(spacing: 14) {
            if recent.isEmpty {
                Image(systemName: "ear.fill")
                    .font(.system(size: 46))
                    .foregroundColor(Color.accentColor)
                Text("Слушаю…")
                    .font(.title2.weight(.bold))
                Text("Включите песню на этом телефоне. Первый результат появится через 6–10 секунд.")
                    .font(.subheadline)
                    .foregroundColor(Color.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Image(systemName: verdict.icon)
                    .font(.system(size: 46))
                    .foregroundColor(verdict.color)
                Text(verdict.title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                Text("Оценка ИИ: \(Int((mean * 100).rounded()))% по последним \(recent.count) фрагментам")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                HStack(spacing: 4) {
                    ForEach(0..<min(vm.liveScores.count, 12), id: \.self) { i in
                        Capsule()
                            .fill(windowColor(Array(vm.liveScores.suffix(12))[i]))
                            .frame(height: 10)
                    }
                }
            }
            Text(vm.liveStatus)
                .font(.caption)
                .foregroundColor(Color.secondary)
                .multilineTextAlignment(.center)
            Button {
                vm.stopLive()
            } label: {
                Label("Остановить и оценить", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Color.red)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }
}
