import Foundation

/// Decides when to ask for suggestions while the conversation is running, and keeps what is on screen.
/// Fed with the recognised words; every callback arrives on the main queue.
@MainActor
final class Prompter {
    private(set) var suggestions: [Suggestion] = []
    /// A request is on its way.
    private(set) var thinking = false
    private(set) var problem: String?
    /// Called after any of the three above changed.
    var onChange: (() -> Void)?

    private var apiKey = ""
    private var context = ""
    private var userLanguage = Language.ru
    private var partnerLanguage = Language.de
    private var active = false

    /// What was said in this session only; the screen may still show older text.
    private var heard = ""
    /// The sentence being heard at the moment.
    private var sentence = ""
    private var earlier: [String] = []
    private var pauseTask: Task<Void, Never>?
    private var requestTask: Task<Void, Never>?
    private var lastRequest = Date.distantPast
    /// The running request has started to appear on screen.
    private var appearing = false
    /// More was said while it was appearing: ask again when it is complete.
    private var askAgain = false

    /// Every sentence suggested so far, including those on screen.
    var suggested: [String] { earlier + suggestions.map(\.say) }

    /// Starts a conversation and asks for opening lines.
    func start(apiKey: String, context: String, userLanguage: Language, partnerLanguage: Language) {
        self.apiKey = apiKey
        self.context = context
        self.userLanguage = userLanguage
        self.partnerLanguage = partnerLanguage
        clear()
        active = true
        request()
    }

    /// Asks at the end of every sentence, without waiting for the speaker to finish; otherwise after a short pause,
    /// or every few seconds during speech without sentence ends.
    func hear(_ text: String) {
        guard active else { return }
        // Only the recent part is sent: shorter requests are answered sooner.
        heard = String((heard + text).suffix(1_500))
        sentence += text
        let ended = text.contains { ".?!。？！।".contains($0) }
        // While the user reads a suggestion aloud, what is on screen has to stay.
        let reading = Speaker.isReading(sentence, suggested: suggested)
        if ended { sentence = "" }
        if reading {
            pauseTask?.cancel()
            return
        }
        if ended || Date().timeIntervalSince(lastRequest) > 3 {
            ask()
        } else {
            pauseTask?.cancel()
            pauseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                self?.ask()
            }
        }
    }

    /// The user does not like the current options.
    func otherOptions() {
        request(rejecting: suggestions.map(\.say))
    }

    /// No more requests; what is on screen stays.
    func stop() {
        active = false
        pauseTask?.cancel()
        requestTask?.cancel()
        appearing = false
        askAgain = false
        thinking = false
        onChange?()
    }

    func clear() {
        pauseTask?.cancel()
        requestTask?.cancel()
        heard = ""
        sentence = ""
        earlier = []
        suggestions = []
        problem = nil
        thinking = false
        appearing = false
        askAgain = false
        onChange?()
    }

    /// Starts a request, unless an answer is just appearing: that one is finished first, so nothing is cut off.
    private func ask() {
        if appearing {
            pauseTask?.cancel()
            askAgain = true
        } else {
            request()
        }
    }

    private func request(rejecting rejected: [String] = []) {
        guard active else { return }
        pauseTask?.cancel()
        requestTask?.cancel()
        appearing = false
        askAgain = false
        lastRequest = Date()
        let request = SuggestionClient.Request(
            context: context, userLanguage: userLanguage.englishName, partnerLanguage: partnerLanguage.englishName,
            heard: heard, earlier: earlier, rejected: rejected)
        thinking = true
        onChange?()
        requestTask = Task { [weak self, apiKey] in
            var answer: [Suggestion] = []
            var failure: String?
            do {
                for try await partial in SuggestionClient.stream(request, apiKey: apiKey) {
                    guard !Task.isCancelled, let self else { return }
                    // An empty answer means there is nothing new to say: what is on screen stays.
                    guard !partial.isEmpty else { continue }
                    answer = partial
                    self.appearing = true
                    self.suggestions = partial
                    self.problem = nil
                    self.onChange?()
                }
            } catch {
                failure = error.localizedDescription
            }
            guard !Task.isCancelled, let self else { return }
            self.earlier = Array((self.earlier + answer.map(\.say)).suffix(8))
            if let failure { self.problem = failure }
            self.thinking = false
            self.appearing = false
            self.onChange?()
            if self.askAgain { self.request() }
        }
    }
}
