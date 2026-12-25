import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var vm = CheckViewModel()
    @StateObject private var store = FeedbackStore()
    @State private var showImporter = false
    @State private var showInfo = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    switch vm.phase {
                    case .idle:
                        idleView
                    case .recording:
                        RecordingView(recorder: vm.recorder) {
                            vm.stopAndCheck()
                        }
                    case .live:
                        LiveView(vm: vm, store: store)
                    case .working(let text):
                        workingView(text)
                    case .result(let r):
                        resultView(r)
                    case .failed(let text):
                        failedView(text)
                    }
                    CalibrationCard(store: store)
                }
                .padding(16)
            }
            .navigationTitle("Кто поёт")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                    }
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let u = urls.first {
                    vm.checkFile(url: u)
                }
            }
            .sheet(isPresented: $showInfo) {
                InfoView()
            }
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground))
    }

    private var idleView: some View {
        VStack(spacing: 14) {
            Image(systemName: "waveform")
                .font(.system(size: 54))
                .foregroundColor(Color.accentColor)
            Text("Человек или нейросеть?")
                .font(.title3.weight(.bold))
            Text("Выберите, как проверить песню. Лучше всего работает файл: микрофон добавляет шум и искажения.")
                .font(.subheadline)
                .foregroundColor(Color.secondary)
                .multilineTextAlignment(.center)
            Button {
                showImporter = true
            } label: {
                Label("Выбрать файл", systemImage: "doc.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button {
                vm.startLive()
            } label: {
                Label("Слушать вживую (песня играет на телефоне)", systemImage: "ear.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            Button {
                vm.startRecording()
            } label: {
                Label("Записать 10–45 секунд", systemImage: "mic.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(cardBackground)
    }

    private func workingView(_ text: String) -> some View {
        VStack(spacing: 14) {
            ProgressView(value: vm.progress)
            Text(text)
                .font(.subheadline)
                .multilineTextAlignment(.center)
            Text("Фрагменты по 5 секунд отправляются на сервер открытой модели SONICS (Hugging Face).")
                .font(.caption)
                .foregroundColor(Color.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(cardBackground)
    }

    private func failedView(_ text: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundColor(Color.orange)
            Text(text)
                .font(.subheadline)
                .multilineTextAlignment(.center)
            Button {
                vm.reset()
            } label: {
                Text("Назад").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(cardBackground)
    }

    private func windowColor(_ p: Double) -> Color {
        if p >= 0.5 { return Color(red: 1.0, green: 0.35, blue: 0.4) }
        return Color.green
    }

    private func resultView(_ r: CheckResult) -> some View {
        let verdict = Verdict(score: r.mean, threshold: store.threshold)
        return VStack(spacing: 16) {
            VStack(spacing: 10) {
                Image(systemName: verdict.icon)
                    .font(.system(size: 46))
                    .foregroundColor(verdict.color)
                Text(verdict.title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                Text(verdict.subtitle)
                    .font(.subheadline)
                    .foregroundColor(Color.secondary)
                    .multilineTextAlignment(.center)
                Text("Оценка ИИ: \(Int((r.mean * 100).rounded()))%")
                    .font(.headline)
                VStack(spacing: 2) {
                    Text("По фрагментам 5 с: \(Int((r.windowMean * 100).rounded()))%")
                    ForEach(0..<r.long.count, id: \.self) { i in
                        Text("Длинная модель \(r.long[i].name): \(Int((r.long[i].value * 100).rounded()))%")
                    }
                }
                .font(.caption)
                .foregroundColor(Color.secondary)
                HStack(spacing: 4) {
                    ForEach(0..<r.scores.count, id: \.self) { i in
                        Capsule()
                            .fill(windowColor(r.scores[i]))
                            .frame(height: 10)
                    }
                }
                Text("Фрагментов, похожих на ИИ: \(r.aiWindows) из \(r.scores.count)")
                    .font(.caption)
                    .foregroundColor(Color.secondary)
                Text("Порог: \(Int((store.threshold * 100).rounded()))%")
                    .font(.caption2)
                    .foregroundColor(Color.secondary)
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(cardBackground)

            feedbackCard(r)

            Button {
                vm.reset()
            } label: {
                Text("Проверить ещё").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private func feedbackCard(_ r: CheckResult) -> some View {
        VStack(spacing: 10) {
            if vm.feedbackSent {
                Label("Спасибо, ответ сохранён", systemImage: "checkmark.circle.fill")
                    .foregroundColor(Color.green)
                    .font(.subheadline.weight(.semibold))
            } else {
                Text("Вы знаете, что это на самом деле? Подтвердите, и приложение подстроит порог под ваши треки.")
                    .font(.footnote)
                    .foregroundColor(Color.secondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    Button {
                        store.add(score: r.mean, isAI: true)
                        vm.feedbackSent = true
                    } label: {
                        Label("Это ИИ", systemImage: "cpu")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.red)
                    Button {
                        store.add(score: r.mean, isAI: false)
                        vm.feedbackSent = true
                    } label: {
                        Label("Человек", systemImage: "person.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.green)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(cardBackground)
    }
}

