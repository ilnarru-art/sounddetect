import Foundation
import AVFoundation

// Непрерывно слушает микрофон и каждые ~6 секунд отдаёт последние 5 секунд (16 кГц, моно)
final class LiveListener {
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let target: AVAudioFormat
    private let lock = NSLock()
    private var samples: [Float] = []
    private var sinceEmit = 0
    private let windowSize = 80000
    private let hop = 96000
    var onWindow: (([Float]) -> Void)?

    init() {
        target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    }

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
        try session.setActive(true)
        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        if inFormat.sampleRate <= 0 {
            throw NSError(domain: "live", code: 1, userInfo: [NSLocalizedDescriptionKey: "микрофон недоступен"])
        }
        guard let conv = AVAudioConverter(from: inFormat, to: target) else {
            throw NSError(domain: "live", code: 2, userInfo: [NSLocalizedDescriptionKey: "не удалось настроить звук"])
        }
        converter = conv
        lock.lock()
        samples = []
        sinceEmit = 0
        lock.unlock()
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: inFormat) { [weak self] buffer, _ in
            self?.process(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func process(_ buffer: AVAudioPCMBuffer) {
        guard let conv = converter else { return }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        var supplied = false
        var convError: NSError?
        _ = conv.convert(to: out, error: &convError) { _, status in
            if supplied {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        if convError != nil { return }
        let n = Int(out.frameLength)
        guard n > 0, let channels = out.floatChannelData else { return }
        let chunk = Array(UnsafeBufferPointer(start: channels[0], count: n))
        var emit: [Float]? = nil
        lock.lock()
        samples.append(contentsOf: chunk)
        if samples.count > windowSize {
            samples.removeFirst(samples.count - windowSize)
        }
        sinceEmit += n
        if sinceEmit >= hop && samples.count >= windowSize {
            emit = samples
            sinceEmit = 0
        }
        lock.unlock()
        if let window = emit {
            DispatchQueue.main.async { [weak self] in
                self?.onWindow?(window)
            }
        }
    }
}
