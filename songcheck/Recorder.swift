import Foundation
import AVFoundation

final class MicRecorder: NSObject, ObservableObject {
    @Published var seconds: Double = 0
    let maxSeconds = 45.0
    var onAutoStop: (() -> Void)?

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var fileURL: URL?

    func requestPermission(_ done: @escaping (Bool) -> Void) {
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async { done(granted) }
        }
    }

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rec.m4a")
        try? FileManager.default.removeItem(at: url)
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 128000
        ]
        let r = try AVAudioRecorder(url: url, settings: settings)
        if !r.record() {
            throw NSError(domain: "rec", code: 1, userInfo: [NSLocalizedDescriptionKey: "запись не началась"])
        }
        recorder = r
        fileURL = url
        seconds = 0
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func tick() {
        guard let r = recorder else { return }
        seconds = r.currentTime
        if seconds >= maxSeconds {
            onAutoStop?()
        }
    }

    // Останавливает запись и возвращает файл
    func stop() -> URL? {
        timer?.invalidate()
        timer = nil
        recorder?.stop()
        recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false)
        return fileURL
    }
}
