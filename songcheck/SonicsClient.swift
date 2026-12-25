import Foundation

enum SonicsError: LocalizedError {
    case waking
    case message(String)

    var errorDescription: String? {
        switch self {
        case .waking: return "Сервер не отвечает"
        case .message(let text): return text
        }
    }
}

// Клиент открытой модели SONICS на Hugging Face (Gradio API)
enum SonicsClient {
    static let base = "https://awsaf49-sonics-fake-song-detection.hf.space"
    static let modelName = "SpecTTTra-γ"
    static let durationName = "5s"

    private static func text(_ s: String) -> Data {
        return s.data(using: .utf8) ?? Data()
    }

    private static func upload(_ wav: Data) async throws -> String {
        guard let url = URL(string: base + "/gradio_api/upload") else {
            throw SonicsError.message("Неверный адрес сервера")
        }
        let boundary = "Boundary-" + UUID().uuidString
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        body.append(text("--\(boundary)\r\n"))
        body.append(text("Content-Disposition: form-data; name=\"files\"; filename=\"clip.wav\"\r\n"))
        body.append(text("Content-Type: audio/wav\r\n\r\n"))
        body.append(wav)
        body.append(text("\r\n--\(boundary)--\r\n"))
        let reply: (Data, URLResponse)
        do {
            reply = try await URLSession.shared.upload(for: request, from: body)
        } catch {
            throw SonicsError.waking
        }
        guard let http = reply.1 as? HTTPURLResponse, http.statusCode == 200 else {
            throw SonicsError.waking
        }
        guard let list = (try? JSONSerialization.jsonObject(with: reply.0)) as? [String],
              let first = list.first else {
            throw SonicsError.waking
        }
        return first
    }

    // Вероятность того, что фрагмент сгенерирован ИИ (0...1)
    static func fakeProbability(wav: Data, model: String = SonicsClient.modelName, duration: String = SonicsClient.durationName) async throws -> Double {
        let path = try await upload(wav)

        guard let callURL = URL(string: base + "/gradio_api/call/predict") else {
            throw SonicsError.message("Неверный адрес сервера")
        }
        var call = URLRequest(url: callURL)
        call.httpMethod = "POST"
        call.timeoutInterval = 60
        call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let fileInfo: [String: Any] = ["path": path, "meta": ["_type": "gradio.FileData"]]
        let payload: [String: Any] = ["data": [fileInfo, model, duration]]
        call.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let first: (Data, URLResponse)
        do {
            first = try await URLSession.shared.data(for: call)
        } catch {
            throw SonicsError.waking
        }
        guard let http = first.1 as? HTTPURLResponse, http.statusCode == 200 else {
            let snippet = String(decoding: first.0.prefix(120), as: UTF8.self)
            throw SonicsError.message("Сервер отклонил запрос: \(snippet)")
        }
        guard let obj = (try? JSONSerialization.jsonObject(with: first.0)) as? [String: Any],
              let eventID = obj["event_id"] as? String,
              let resultURL = URL(string: base + "/gradio_api/call/predict/" + eventID) else {
            throw SonicsError.message("Сервер не вернул номер задачи")
        }
        var resultRequest = URLRequest(url: resultURL)
        resultRequest.timeoutInterval = 300
        let second: (Data, URLResponse)
        do {
            second = try await URLSession.shared.data(for: resultRequest)
        } catch {
            throw SonicsError.waking
        }
        let body = String(decoding: second.0, as: UTF8.self)
        return try parse(body)
    }

    // Повторяет запрос, пока «просыпается» бесплатный сервер
    static func fakeProbabilityWithRetry(wav: Data, model: String = SonicsClient.modelName, duration: String = SonicsClient.durationName, onWait: @escaping (String) -> Void) async throws -> Double {
        let maxAttempts = 12
        for attempt in 1...maxAttempts {
            do {
                return try await fakeProbability(wav: wav, model: model, duration: duration)
            } catch SonicsError.waking {
                if attempt == maxAttempts { break }
                onWait("Сервер просыпается, жду… (\(attempt) из \(maxAttempts - 1))")
                try await Task.sleep(nanoseconds: 15_000_000_000)
            }
        }
        throw SonicsError.message("Сервер Hugging Face не отвечает. Бесплатные серверы иногда спят или перегружены. Попробуйте через несколько минут.")
    }

    private static func parse(_ body: String) throws -> Double {
        var event = ""
        for raw in body.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("event:") {
                event = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("data:") {
                let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if event == "error" {
                    throw SonicsError.message("Ошибка сервера: \(payload.prefix(120))")
                }
                if event == "complete" {
                    return try extractFake(payload)
                }
            }
        }
        throw SonicsError.message("Сервер не вернул результат")
    }

    private static func number(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }

    private static func extractFake(_ payload: String) throws -> Double {
        guard let data = payload.data(using: .utf8),
              let list = (try? JSONSerialization.jsonObject(with: data)) as? [Any],
              let item = list.first as? [String: Any] else {
            throw SonicsError.message("Непонятный ответ сервера: \(payload.prefix(120))")
        }
        if let confs = item["confidences"] as? [[String: Any]] {
            for c in confs {
                if (c["label"] as? String) == "Fake", let v = number(c["confidence"]) {
                    return min(1.0, max(0.0, v))
                }
            }
            for c in confs {
                if (c["label"] as? String) == "Real", let v = number(c["confidence"]) {
                    return min(1.0, max(0.0, 1.0 - v))
                }
            }
        }
        throw SonicsError.message("Ответ сервера: \(payload.prefix(120))")
    }
}
