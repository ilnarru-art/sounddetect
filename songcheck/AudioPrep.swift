import Foundation
import AVFoundation

enum AudioPrepError: LocalizedError {
    case tooShort
    case silent
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .tooShort: return "Запись слишком короткая: нужно хотя бы 6 секунд."
        case .silent: return "В записи почти тишина. Сделайте погромче или поднесите телефон ближе к колонке."
        case .unreadable(let text): return "Не удалось прочитать аудио: \(text)"
        }
    }
}

enum AudioPrep {
    static let targetRate = 16000.0
    static let clipSeconds = 5.0

    // Нарезает аудио на 5-секундные окна (16 кГц, моно, WAV), равномерно по всей длине
    static func makeClips(from url: URL, maxClips: Int) throws -> [Data] {
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw AudioPrepError.unreadable(error.localizedDescription)
        }
        let inRate = file.processingFormat.sampleRate
        if inRate <= 0 { throw AudioPrepError.unreadable("неизвестная частота") }
        let total = Double(file.length) / inRate
        if total < clipSeconds + 0.5 { throw AudioPrepError.tooShort }
        guard let target = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: targetRate,
            channels: 1,
            interleaved: false
        ) else {
            throw AudioPrepError.unreadable("формат")
        }
        let possible = Int(total / clipSeconds)
        let count = max(1, min(maxClips, possible))
        var clips: [Data] = []
        for i in 0..<count {
            let start = (total - clipSeconds) * (Double(i) + 0.5) / Double(count)
            guard let samples = readClip(file: file, start: start, seconds: clipSeconds, target: target) else { continue }
            if rms(samples) < 0.002 { continue }
            clips.append(wavData(samples))
        }
        if clips.isEmpty { throw AudioPrepError.silent }
        return clips
    }

    // Один длинный фрагмент (до 120 секунд, из середины трека) для моделей на 120 секунд
    static func makeLongClip(from url: URL, seconds: Double) throws -> Data? {
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw AudioPrepError.unreadable(error.localizedDescription)
        }
        let inRate = file.processingFormat.sampleRate
        if inRate <= 0 { return nil }
        let total = Double(file.length) / inRate
        if total < 30 { return nil }
        guard let target = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: targetRate,
            channels: 1,
            interleaved: false
        ) else {
            return nil
        }
        let length = min(seconds, total)
        let start = (total - length) / 2.0
        var all: [Float] = []
        var done = 0.0
        while done < length - 0.01 {
            let part = min(10.0, length - done)
            guard let samples = readClip(file: file, start: start + done, seconds: part, target: target) else { break }
            all.append(contentsOf: samples)
            done += part
        }
        if all.count < Int(targetRate * 20) { return nil }
        if rms(all) < 0.002 { return nil }
        return wavData(all)
    }

    private static func readClip(file: AVAudioFile, start: Double, seconds: Double, target: AVAudioFormat) -> [Float]? {
        let inFormat = file.processingFormat
        let frames = AVAudioFrameCount(seconds * inFormat.sampleRate)
        let startFrame = AVAudioFramePosition(start * inFormat.sampleRate)
        if startFrame + AVAudioFramePosition(frames) > file.length { return nil }
        file.framePosition = startFrame
        guard let buffer = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: frames) else { return nil }
        do {
            try file.read(into: buffer, frameCount: frames)
        } catch {
            return nil
        }
        if buffer.frameLength == 0 { return nil }
        guard let converter = AVAudioConverter(from: inFormat, to: target) else { return nil }
        let outCapacity = AVAudioFrameCount(seconds * targetRate) + 2048
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: outCapacity) else { return nil }
        var supplied = false
        var convError: NSError?
        _ = converter.convert(to: out, error: &convError) { _, status in
            if supplied {
                status.pointee = .endOfStream
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        if convError != nil { return nil }
        let n = Int(out.frameLength)
        if Double(n) < seconds * targetRate * 0.9 { return nil }
        guard let channels = out.floatChannelData else { return nil }
        return Array(UnsafeBufferPointer(start: channels[0], count: n))
    }

    static func rms(_ samples: [Float]) -> Double {
        if samples.isEmpty { return 0 }
        var sum = 0.0
        for s in samples {
            if s.isFinite { sum += Double(s) * Double(s) }
        }
        return (sum / Double(samples.count)).squareRoot()
    }

    static func wavData(_ samples: [Float]) -> Data {
        var pcm = Data(capacity: samples.count * 2)
        for s in samples {
            let c: Float = s.isFinite ? max(-1.0, min(1.0, s)) : 0
            let v = Int16(c * 32767.0)
            withUnsafeBytes(of: v.littleEndian) { pcm.append(contentsOf: $0) }
        }
        var d = Data()
        func put32(_ x: UInt32) {
            withUnsafeBytes(of: x.littleEndian) { d.append(contentsOf: $0) }
        }
        func put16(_ x: UInt16) {
            withUnsafeBytes(of: x.littleEndian) { d.append(contentsOf: $0) }
        }
        d.append(contentsOf: Array("RIFF".utf8))
        put32(UInt32(36 + pcm.count))
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8))
        put32(16)
        put16(1)
        put16(1)
        put32(UInt32(targetRate))
        put32(UInt32(targetRate) * 2)
        put16(2)
        put16(16)
        d.append(contentsOf: Array("data".utf8))
        put32(UInt32(pcm.count))
        d.append(pcm)
        return d
    }
}
