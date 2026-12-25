import SwiftUI
import AVFoundation

@MainActor
final class CheckViewModel: ObservableObject {
    enum Phase {
        case idle
        case recording
        case working(String)
        case result(CheckResult)
        case failed(String)
    }

    @Published var phase: Phase = .idle
    @Published var progress: Double = 0
    @Published var feedbackSent = false
    let recorder = MicRecorder()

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
        run(url: file)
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
            run(url: dest)
        } catch {
            phase = .failed("Не удалось открыть файл: \(error.localizedDescription)")
        }
    }

    private func run(url: URL) {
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
                self.phase = .result(CheckResult(scores: scores))
            } catch {
                self.phase = .failed(error.localizedDescription)
            }
        }
    }
}
