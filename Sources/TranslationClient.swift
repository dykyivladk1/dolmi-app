import Foundation

/// One live translation session of OpenAI (`gpt-realtime-translate`) over a WebSocket.
/// Audio goes in and comes out as PCM16, mono, 24 kHz. Every callback arrives on the main queue.
final class TranslationClient: NSObject, URLSessionWebSocketDelegate {
    struct Failure {
        let message: String
        /// Retrying cannot help (wrong key, no credit).
        let fatal: Bool
    }

    enum Event {
        case ready
        case audio(Data)
        case translated(String)
        case heard(String)
        /// An error the session survives.
        case warning(String)
        /// The session is over. `nil` means it ended as asked.
        case closed(Failure?)
    }

    var onEvent: ((Event) -> Void)?

    private let apiKey: String
    private let language: String
    private let transcribeSource: Bool
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var pingTimer: Timer?
    private var readyTimer: Timer?
    private var isReady = false
    private var isClosing = false
    private var isDone = false
    /// Audio recorded while the connection is still opening, so the first words are not lost (about 6 s).
    private var backlog: [Data] = []
    private let backlogLimit = 60

    init(apiKey: String, language: String = "ru", transcribeSource: Bool = false) {
        self.apiKey = apiKey
        self.language = language
        self.transcribeSource = transcribeSource
    }

    func connect() {
        var request = URLRequest(url: URL(string: "wss://api.openai.com/v1/realtime/translations?model=gpt-realtime-translate")!)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: .main)
        let task = session.webSocketTask(with: request)
        task.maximumMessageSize = 16 * 1024 * 1024
        self.session = session
        self.task = task
        task.resume()
        receive()
        readyTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { [weak self] _ in
            self?.end(Failure(message: "Сервер не отвечает", fatal: false))
        }
    }

    func send(audio: Data) {
        guard !isDone, !isClosing else { return }
        guard isReady else {
            backlog.append(audio)
            if backlog.count > backlogLimit { backlog.removeFirst() }
            return
        }
        send(["type": "session.input_audio_buffer.append", "audio": audio.base64EncodedString()])
    }

    /// Asks the server to translate what it still holds and then close. Ends with `.closed(nil)`.
    func finish() {
        guard !isDone, !isClosing else { return }
        guard isReady else { return end(nil) }
        isClosing = true
        send(["type": "session.close"])
    }

    /// Drops the connection without any further callback.
    func cancel() {
        onEvent = nil
        end(nil)
    }

    // MARK: - Wire

    private func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message),
              let text = String(data: data, encoding: .utf8) else { return }
        task?.send(.string(text)) { [weak self] error in
            guard let error else { return }
            DispatchQueue.main.async { self?.transportFailed(error) }
        }
    }

    private func receive() {
        task?.receive { [weak self] result in
            DispatchQueue.main.async {
                guard let self, !self.isDone else { return }
                switch result {
                case .failure(let error):
                    self.transportFailed(error)
                case .success(let message):
                    switch message {
                    case .string(let text): self.handle(Data(text.utf8))
                    case .data(let data): self.handle(data)
                    @unknown default: break
                    }
                    self.receive()
                }
            }
        }
    }

    private func handle(_ data: Data) {
        guard let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = event["type"] as? String else { return }
        switch type {
        case "session.created":
            var audio: [String: Any] = ["output": ["language": language]]
            if transcribeSource {
                audio["input"] = ["transcription": ["model": "gpt-realtime-whisper"]]
            }
            send(["type": "session.update", "session": ["audio": audio]])
        case "session.updated":
            guard !isReady else { return }
            isReady = true
            readyTimer?.invalidate()
            startPinging()
            backlog.forEach { send(audio: $0) }
            backlog.removeAll()
            onEvent?(.ready)
        case "session.output_audio.delta":
            if let delta = event["delta"] as? String, let pcm = Data(base64Encoded: delta) {
                onEvent?(.audio(pcm))
            }
        case "session.output_transcript.delta":
            if let delta = event["delta"] as? String { onEvent?(.translated(delta)) }
        case "session.input_transcript.delta":
            if let delta = event["delta"] as? String { onEvent?(.heard(delta)) }
        case "session.closed":
            end(isClosing ? nil : Failure(message: "Сессия завершена сервером", fatal: false))
        case "error":
            let error = event["error"] as? [String: Any]
            let code = error?["code"] as? String ?? ""
            let message = error?["message"] as? String ?? "неизвестная ошибка"
            if ["invalid_api_key", "insufficient_quota", "model_not_found"].contains(code) {
                end(Failure(message: message, fatal: true))
            } else if !isReady {
                // The session could not even be set up: the same request would fail again.
                end(Failure(message: message, fatal: true))
            } else {
                onEvent?(.warning(message))
            }
        default:
            break
        }
    }

    private func startPinging() {
        pingTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.task?.sendPing { error in
                guard let error else { return }
                DispatchQueue.main.async { self?.transportFailed(error) }
            }
        }
    }

    private func transportFailed(_ error: Error) {
        if isClosing { return end(nil) }
        let status = (task?.response as? HTTPURLResponse)?.statusCode
        switch status {
        case 401: end(Failure(message: "OpenAI не принял ключ. Проверь его в настройках.", fatal: true))
        case 403: end(Failure(message: "У этого ключа нет доступа к переводу.", fatal: true))
        case 429: end(Failure(message: "Лимит OpenAI исчерпан или закончились деньги на счёте.", fatal: true))
        default: end(Failure(message: error.localizedDescription, fatal: false))
        }
    }

    private func end(_ failure: Failure?) {
        guard !isDone else { return }
        isDone = true
        pingTimer?.invalidate()
        readyTimer?.invalidate()
        backlog.removeAll()
        task?.cancel(with: .normalClosure, reason: nil)
        session?.invalidateAndCancel()
        task = nil
        session = nil
        onEvent?(.closed(failure))
    }

    // MARK: - URLSessionWebSocketDelegate

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        let text = reason.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        end(isClosing ? nil : Failure(message: "Соединение закрыто \(text)", fatal: false))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { transportFailed(error) }
    }
}
