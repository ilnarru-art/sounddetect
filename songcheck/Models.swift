import SwiftUI

// Итог проверки: вероятность ИИ (0...1) по каждому 5-секундному фрагменту
struct LongScore {
    let name: String
    let value: Double
}

struct CheckResult {
    let scores: [Double]
    var long: [LongScore] = []

    // Среднее по 5-секундным фрагментам
    var windowMean: Double {
        if scores.isEmpty { return 0 }
        return scores.reduce(0, +) / Double(scores.count)
    }

    // Главная оценка: если есть длинные модели, берём их среднее, иначе фрагменты
    var mean: Double {
        if long.isEmpty { return windowMean }
        return long.reduce(0.0) { $0 + $1.value } / Double(long.count)
    }

    var aiWindows: Int {
        return scores.filter { $0 >= 0.5 }.count
    }
}

// Вердикт по оценке и порогу
struct Verdict {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color

    init(score: Double, threshold: Double) {
        let margin = 0.12
        if score >= threshold + margin {
            title = "Похоже на нейросеть"
            subtitle = "Фрагменты в основном выглядят как сгенерированные"
            icon = "cpu"
            color = Color(red: 1.0, green: 0.35, blue: 0.4)
        } else if score >= threshold {
            title = "Возможно, нейросеть"
            subtitle = "Результат близок к границе, нужна проверка"
            icon = "questionmark.circle"
            color = Color.orange
        } else if score >= threshold - margin {
            title = "Возможно, человек"
            subtitle = "Результат близок к границе, нужна проверка"
            icon = "questionmark.circle"
            color = Color.yellow
        } else {
            title = "Скорее человек"
            subtitle = "Признаков генерации почти нет"
            icon = "person.fill"
            color = Color.green
        }
    }
}

// Ответы пользователя «это ИИ / это человек» и подстройка порога
struct FeedbackEntry: Codable, Identifiable {
    var id = UUID()
    let date: Date
    let score: Double
    let isAI: Bool
}

final class FeedbackStore: ObservableObject {
    @Published private(set) var entries: [FeedbackEntry] = []
    private let storeKey = "feedbackEntries.v1"

    init() {
        load()
    }

    var aiCount: Int {
        return entries.filter { $0.isAI }.count
    }

    var humanCount: Int {
        return entries.filter { !$0.isAI }.count
    }

    // Подстройка возможна, когда есть хотя бы по 2 ответа каждого типа
    var isCalibrated: Bool {
        return aiCount >= 2 && humanCount >= 2
    }

    // Точность при стандартном пороге 0.5 на ваших ответах
    var defaultAccuracy: Double? {
        if entries.isEmpty { return nil }
        var ok = 0
        for e in entries {
            if (e.score >= 0.5) == e.isAI { ok += 1 }
        }
        return Double(ok) / Double(entries.count)
    }

    // Лучший порог и точность на ваших ответах
    var calibration: (threshold: Double, accuracy: Double)? {
        if !isCalibrated { return nil }
        let values = Array(Set(entries.map { $0.score })).sorted()
        var candidates: [Double] = [0.5]
        if values.count >= 2 {
            for i in 0..<(values.count - 1) {
                candidates.append((values[i] + values[i + 1]) / 2.0)
            }
        }
        var best = 0.5
        var bestAcc = -1.0
        for t in candidates {
            var ok = 0
            for e in entries {
                if (e.score >= t) == e.isAI { ok += 1 }
            }
            let acc = Double(ok) / Double(entries.count)
            let better = acc > bestAcc + 0.000001
            let sameButCloser = abs(acc - bestAcc) <= 0.000001 && abs(t - 0.5) < abs(best - 0.5)
            if better || sameButCloser {
                best = t
                bestAcc = acc
            }
        }
        return (best, bestAcc)
    }

    var threshold: Double {
        if let c = calibration { return c.threshold }
        return 0.5
    }

    func add(score: Double, isAI: Bool) {
        entries.append(FeedbackEntry(date: Date(), score: score, isAI: isAI))
        save()
    }

    func clear() {
        entries = []
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storeKey) else { return }
        if let list = try? JSONDecoder().decode([FeedbackEntry].self, from: data) {
            entries = list
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: storeKey)
        }
    }
}
