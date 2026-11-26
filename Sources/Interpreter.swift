import AVFoundation
import UIKit

/// Ties the microphone, the translation session and the headphones together.
@MainActor
final class Interpreter: ObservableObject {
    enum State { case idle, connecting, listening, finishing }

    @Published private(set) var state = State.idle
    @Published private(set) var translation = ""
    @Published private(set) var original = ""
    @Published private(set) var level: Float = 0
    @Published private(set) var headphones = true
    @Published var problem: String?
    /// True while the running (or last) session prompts the user with things to say.
    @Published private(set) var assisting = false
    @Published private(set) var suggestions: [Suggestion] = []
    /// A suggestion request is on its way.
    @Published private(set) var thinking = false
    @Published private(set) var suggestionProblem: String?
    @Published private(set) var userSpeaking = false

    /// The translation costs money per minute, so a forgotten session ends by itself.
    private let sessionLimit: TimeInterval = 60 * 60
    private let retryLimit = 6
    private let textLimit = 6_000

    private let audio = AudioIO()
    private var client: TranslationClient?
    private var retries = 0
    private var retryTask: Task<Void, Never>?
    private var finishTask: Task<Void, Never>?
    private var limitTask: Task<Void, Never>?
    private var apiKey = ""
    private var language = Language.ru
    private var showOriginal = false
    private var useHeadsetMic = false
    private var interrupted = false

    /// What was said in this session only; the screen may still show older text.
    private var heard = ""
    private var translated = ""
    private var context = ""
    private var partnerLanguage = Language.de
    private var earlier: [String] = []
    private var pauseTask: Task<Void, Never>?
    private var suggestionTask: Task<Void, Never>?
    /// Since when there is speech no suggestion has answered yet.
    private var unansweredSince: Date?
    private var utterance = ""
    private var lastHeard = Date.distantPast
    private var speakerTask: Task<Void, Never>?

    init() {
        audio.onInput = { [weak self] data, level in
            MainActor.assumeIsolated {
                guard let self, self.state == .connecting || self.state == .listening else { return }
                self.level = level
                self.client?.send(audio: data)
            }
        }
        observeAudioSystem()
    }

    func toggle() {
        switch state {
        case .idle: Task { await start() }
        case .connecting, .listening: finish()
        case .finishing: stop()
        }
    }

    private func start() async {
        problem = nil
        apiKey = Keychain.apiKey
        guard !apiKey.isEmpty else {
            problem = "Сначала вставь ключ OpenAI в настройках."
            return
        }
        state = .connecting
        guard await AVAudioApplication.requestRecordPermission() else {
            state = .idle
            problem = "Разреши микрофон: Настройки → Переводчик → Микрофон."
            return
        }
        guard state == .connecting else { return }
        language = UserDefaults.standard.string(forKey: "targetLanguage").flatMap(Language.init) ?? .ru
        showOriginal = UserDefaults.standard.bool(forKey: "showOriginal")
        useHeadsetMic = UserDefaults.standard.bool(forKey: "useHeadsetMic")
        assisting = UserDefaults.standard.bool(forKey: "suggestions")
        context = (UserDefaults.standard.string(forKey: "conversationContext") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        partnerLanguage = UserDefaults.standard.string(forKey: "partnerLanguage").flatMap(Language.init) ?? .de
        heard = ""
        translated = ""
        earlier = []
        suggestions = []
        suggestionProblem = nil
        utterance = ""
        retries = 0
        interrupted = false
        do {
            try startAudio()
        } catch {
            return stop(problem: "Не удалось включить микрофон: \(error.localizedDescription)")
        }
        UIApplication.shared.isIdleTimerDisabled = true
        limitTask = Task { [weak self, sessionLimit] in
            try? await Task.sleep(for: .seconds(sessionLimit))
            guard !Task.isCancelled else { return }
            self?.finish()
            self?.problem = "Прошёл час, перевод остановлен. Нажми кнопку, чтобы продолжить."
        }
        openClient()
        if assisting { requestSuggestions() }
    }

    private func startAudio() throws {
        try AudioIO.activateSession(useHeadsetMic: useHeadsetMic)
        try audio.start()
        headphones = AudioIO.headphonesConnected
    }

    private func openClient() {
        client?.cancel()
        let client = TranslationClient(apiKey: apiKey, language: language.rawValue, transcribeSource: showOriginal || assisting)
        client.onEvent = { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        self.client = client
        client.connect()
    }

    private func handle(_ event: TranslationClient.Event) {
        switch event {
        case .ready:
            retries = 0
            problem = nil
            if state == .connecting { state = .listening }
        case .audio(let pcm):
            audio.play(pcm)
        case .translated(let text):
            translation = String((translation + text).suffix(textLimit))
            translated = String((translated + text).suffix(textLimit / 2))
            waitForPause()
        case .heard(let text):
            original = String((original + text).suffix(textLimit))
            heard = String((heard + text).suffix(textLimit / 2))
            noteSpeaker(text)
            waitForPause()
        case .warning(let message):
            problem = message
        case .closed(let failure):
            client = nil
            if state == .finishing {
                drainAndStop()
            } else if let failure {
                reconnect(after: failure)
            } else {
                stop()
            }
        }
    }

    private func reconnect(after failure: TranslationClient.Failure) {
        guard !failure.fatal, retries < retryLimit else { return stop(problem: failure.message) }
        retries += 1
        state = .connecting
        problem = "Связь прервалась, подключаюсь снова…"
        let delay = min(pow(2, Double(retries - 1)), 10)
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, self.state == .connecting else { return }
            self.openClient()
        }
    }

    /// Stops listening but lets the last sentence be translated and heard.
    private func finish() {
        guard state == .listening, let client else { return stop() }
        state = .finishing
        level = 0
        stopAssisting()
        finishTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
        client.finish()
    }

    private func drainAndStop() {
        finishTask?.cancel()
        finishTask = Task { [weak self] in
            for _ in 0..<150 {
                guard let self, self.audio.isPlaying else { break }
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
            }
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop(problem: String? = nil) {
        retryTask?.cancel()
        finishTask?.cancel()
        limitTask?.cancel()
        client?.cancel()
        client = nil
        audio.stop()
        AudioIO.deactivateSession()
        UIApplication.shared.isIdleTimerDisabled = false
        level = 0
        interrupted = false
        stopAssisting()
        state = .idle
        if let problem { self.problem = problem }
    }

    func clearText() {
        translation = ""
        original = ""
        heard = ""
        translated = ""
        earlier = []
        suggestions = []
        suggestionProblem = nil
    }

    // MARK: - Suggestions

    /// The user does not like the current options.
    func otherSuggestions() {
        requestSuggestions(rejecting: suggestions.map(\.say))
    }

    /// Asks once the speaker pauses; during a long monologue, every few seconds.
    private func waitForPause() {
        guard assisting, state == .listening else { return }
        let since = unansweredSince ?? Date()
        unansweredSince = since
        let delay = Date().timeIntervalSince(since) > 8 ? 0 : 1.5
        pauseTask?.cancel()
        pauseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.requestSuggestions()
        }
    }

    private func requestSuggestions(rejecting rejected: [String] = []) {
        guard assisting, state == .connecting || state == .listening else { return }
        pauseTask?.cancel()
        suggestionTask?.cancel()
        unansweredSince = nil
        let request = SuggestionClient.Request(
            context: context, userLanguage: language.englishName, partnerLanguage: partnerLanguage.englishName,
            heard: heard, translated: translated, earlier: earlier, rejected: rejected)
        thinking = true
        suggestionTask = Task { [weak self, apiKey] in
            do {
                let new = try await SuggestionClient.suggest(request, apiKey: apiKey)
                guard !Task.isCancelled, let self else { return }
                self.thinking = false
                self.suggestionProblem = nil
                // An empty list means there is nothing new to answer: what is on screen stays.
                if !new.isEmpty {
                    self.suggestions = new
                    self.earlier = Array((self.earlier + new.map(\.say)).suffix(9))
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.thinking = false
                self.suggestionProblem = error.localizedDescription
            }
        }
    }

    private func noteSpeaker(_ text: String) {
        if Date().timeIntervalSince(lastHeard) > 1.5 { utterance = "" }
        lastHeard = Date()
        utterance = String((utterance + text).suffix(80))
        userSpeaking = Speaker.isUser(utterance, language: language.rawValue, suggested: earlier)
        speakerTask?.cancel()
        speakerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.userSpeaking = false
        }
    }

    private func stopAssisting() {
        pauseTask?.cancel()
        suggestionTask?.cancel()
        speakerTask?.cancel()
        unansweredSince = nil
        thinking = false
        userSpeaking = false
    }

    // MARK: - Calls, Siri, plugging headphones in and out

    private func observeAudioSystem() {
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            MainActor.assumeIsolated { self?.interruption(type) }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.headphones = AudioIO.headphonesConnected }
        }
        // The engine stops itself when the audio hardware changes; it has to be built again.
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartAudio() }
        }
    }

    private func interruption(_ type: AVAudioSession.InterruptionType?) {
        guard state != .idle, let type else { return }
        switch type {
        case .began:
            interrupted = true
            audio.stop()
            level = 0
            problem = "Пауза: звонок или другое приложение заняло звук."
        case .ended:
            interrupted = false
            problem = nil
            restartAudio()
        @unknown default:
            break
        }
    }

    private func restartAudio() {
        guard state != .idle, !interrupted else { return }
        do {
            try startAudio()
        } catch {
            stop(problem: "Звук прервался: \(error.localizedDescription)")
        }
    }
}
