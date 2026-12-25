import SwiftUI
import AVFoundation

@MainActor
final class CheckViewModel: ObservableObject {
    enum Phase {
        case idle
        case recording
        case live
        case working(String)
        case result(CheckResult)
        case failed(String)
    }

    @Published var phase: Phase = .idle
    @Published var progress: Double = 0
    @Published var feedbackSent = false
    @Published var liveScores: [Double] = []
    @Published var liveStatus = ""
    let recorder = MicRecorder()
    private let live = LiveListener()
    private var liveBusy = false

    init() {
        recorder.onAutoStop = { [weak self] in
            self?.stopAndCheck()
        }
    }

    func reset() {
        phase = .idle
        progress = 0
        feedbackSent = false
    }

    // Живое прослушивание: звук песни, которая играет на этом телефоне, ловится микрофоном
    func startLive() {
        feedbackSent = false
        recorder.requestPermission { [weak self] granted in
            guard let self = self else { return }
            if !granted {
                self.phase = .failed("Нет доступа к микрофону. Разрешите его: Настройки → Кто поёт → Микрофон.")
                return
            }
            self.liveScores = []
            self.liveBusy = false
            self.liveStatus = "Слушаю… первый результат через несколько секунд"
            self.live.onWindow = { [weak self] samples in
                self?.liveWindow(samples)
            }
            do {
                try self.live.start()
                self.phase = .live
            } catch {
                self.phase = .failed("Не удалось начать прослушивание: \(error.localizedDescription)")
            }
        }
    }

    private func liveWindow(_ samples: [Float]) {
        guard case .live = phase else { return }
        if liveBusy { return }
        if AudioPrep.rms(samples) < 0.003 {
            liveStatus = "Тихо. Включите музыку погромче или поднесите телефон ближе."
            return
        }
        liveBusy = true
        liveStatus = "Проверяю фрагмент…"
        let wav = AudioPrep.wavData(samples)
        Task {
            do {
                let p = try await SonicsClient.fakeProbability(wav: wav)
                self.liveScores.append(p)
                self.liveStatus = "Слушаю… проверено фрагментов: \(self.liveScores.count)"
            } catch SonicsError.waking {
                self.liveStatus = "Сервер просыпается, жду…"
            } catch {
                self.liveStatus = error.localizedDescription
            }
            self.liveBusy = false
        }
    }

    func stopLive() {
        live.stop()
        live.onWindow = nil
        if liveScores.isEmpty {
            phase = .idle
        } else {
            phase = .result(CheckResult(scores: Array(liveScores.suffix(12))))
        }
    }

    func startRecording() {
        feedbackSent = false
        recorder.requestPermission { [weak self] granted in
            guard let self = self else { return }
            if !granted {
                self.phase = .failed("Нет доступа к микрофону. Разрешите его: Настройки → Кто поёт → Микрофон.")
                return
            }
            do {
                try self.recorder.start()
                self.phase = .recording
            } catch {
                self.phase = .failed("Не удалось начать запись: \(error.localizedDescription)")
            }
        }
    }

    func stopAndCheck() {
        guard case .recording = phase else { return }
        let seconds = recorder.seconds
        let url = recorder.stop()
        guard let file = url, seconds >= 10 else {
            phase = .failed("Запись слишком короткая. Нужно хотя бы 10 секунд, лучше 30.")
            return
        }
        run(url: file, allowLong: false)
    }

    func checkFile(url: URL) {
        feedbackSent = false
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
            let dest = FileManager.default.temporaryDirectory.appendingPathComponent("import.\(ext)")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: url, to: dest)
            run(url: dest, allowLong: true)
        } catch {
            phase = .failed("Не удалось открыть файл: \(error.localizedDescription)")
        }
    }

    private func run(url: URL, allowLong: Bool) {
        phase = .working("Готовлю фрагменты…")
        progress = 0
        Task {
            do {
                let clips = try await Task.detached { () throws -> [Data] in
                    return try AudioPrep.makeClips(from: url, maxClips: 8)
                }.value
                var scores: [Double] = []
                for (i, clip) in clips.enumerated() {
                    self.phase = .working("Проверяю фрагмент \(i + 1) из \(clips.count)…")
                    let p = try await SonicsClient.fakeProbabilityWithRetry(wav: clip) { text in
                        Task { @MainActor in
                            self.phase = .working(text)
                        }
                    }
                    scores.append(p)
                    self.progress = Double(i + 1) / Double(clips.count)
                }
                var longScores: [LongScore] = []
                if allowLong {
                    let longClip = try await Task.detached { () throws -> Data? in
                        return try AudioPrep.makeLongClip(from: url, seconds: 120)
                    }.value
                    if let wav = longClip {
                        let models = ["SpecTTTra-γ", "SpecTTTra-β", "SpecTTTra-α"]
                        for (i, name) in models.enumerated() {
                            self.phase = .working("Длинная модель \(name) (\(i + 1) из \(models.count)), это может занять до минуты…")
                            self.progress = Double(i) / Double(models.count)
                            if let p = try? await SonicsClient.fakeProbabilityWithRetry(wav: wav, model: name, duration: "120s", onWait: { text in
                                Task { @MainActor in
                                    self.phase = .working(text)
                                }
                            }) {
                                longScores.append(LongScore(name: name, value: p))
                            }
                        }
                    }
                }
                self.phase = .result(CheckResult(scores: scores, long: longScores))
            } catch {
                self.phase = .failed(error.localizedDescription)
            }
        }
    }
}
