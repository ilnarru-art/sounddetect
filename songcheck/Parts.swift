import SwiftUI

struct RecordingView: View {
    @ObservedObject var recorder: MicRecorder
    let onStop: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "mic.fill")
                .font(.system(size: 46))
                .foregroundColor(Color.red)
            Text(String(format: "%.0f с", recorder.seconds))
                .font(.system(size: 40, weight: .bold, design: .rounded))
            Text("Включите песню рядом с телефоном. Нужно хотя бы 10 секунд, лучше 30. Запись остановится сама на 45 секундах.")
                .font(.footnote)
                .foregroundColor(Color.secondary)
                .multilineTextAlignment(.center)
            Button(action: onStop) {
                Text(recorder.seconds < 10 ? "Ещё немного…" : "Стоп и проверить")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(recorder.seconds < 10)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }
}

struct CalibrationCard: View {
    @ObservedObject var store: FeedbackStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Подстройка под вас")
                .font(.headline)
            if store.entries.isEmpty {
                Text("Пока нет ответов. После проверки нажимайте «Это ИИ» или «Человек». Когда наберётся хотя бы по два ответа каждого типа, приложение подберёт порог.")
                    .font(.footnote)
                    .foregroundColor(Color.secondary)
            } else {
                Text("Ответов: \(store.entries.count) (ИИ: \(store.aiCount), человек: \(store.humanCount))")
                    .font(.footnote)
                if let base = store.defaultAccuracy {
                    Text("Угадано с порогом 50%: \(Int((base * 100).rounded()))%")
                        .font(.footnote)
                        .foregroundColor(Color.secondary)
                }
                if let c = store.calibration {
                    Text("Лучший порог: \(Int((c.threshold * 100).rounded()))%, угадано: \(Int((c.accuracy * 100).rounded()))%")
                        .font(.footnote.weight(.semibold))
                } else {
                    Text("Нужно ещё ответов, чтобы подобрать порог.")
                        .font(.footnote)
                        .foregroundColor(Color.secondary)
                }
                Button(role: .destructive) {
                    store.clear()
                } label: {
                    Text("Сбросить ответы")
                        .font(.footnote)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }
}

struct InfoView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Как это работает")
                        .font(.headline)
                    Text("Приложение режет песню на фрагменты по 5 секунд и отправляет их на открытую модель SONICS (бесплатный сервер Hugging Face). Модель оценивает вероятность того, что фрагмент сгенерирован нейросетью (Suno, Udio). Затем оценки усредняются.")
                    Text("Живое прослушивание")
                        .font(.headline)
                    Text("Нажмите «Слушать вживую», затем откройте плеер и включите песню на динамике телефона. Приложение продолжает слушать в фоне и обновляет результат каждые несколько секунд. iOS не позволяет приложению напрямую брать звук других программ, поэтому звук ловится микрофоном: в наушниках это не работает, а шум и тихий звук снижают точность.")
                    Text("Конфиденциальность")
                        .font(.headline)
                    Text("Фрагменты уходят на чужой сервер. Не проверяйте записи, которые нельзя передавать третьим лицам.")
                    Text("Ограничения")
                        .font(.headline)
                    Text("Модель обучена на музыке Suno и Udio и может ошибаться на других генераторах и на сильно обработанной человеческой музыке. Через микрофон точность ниже, чем по файлу. Бесплатный сервер иногда спит: первый запрос может идти несколько минут.")
                    Text("Подстройка")
                        .font(.headline)
                    Text("Кнопки «Это ИИ» и «Человек» не переобучают модель. Они сохраняют ваши подтверждённые примеры на телефоне и помогают подобрать порог, при котором вердикт чаще совпадает с вашими ответами.")
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("О приложении")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }
}
