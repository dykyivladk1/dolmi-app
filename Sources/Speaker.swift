import Foundation
import NaturalLanguage

/// Guesses from the recognised words whether the user is the one talking. There is no voice identification: the user
/// is recognised by speaking their own language, or by reading a suggested sentence aloud.
enum Speaker {
    static func isUser(_ speech: String, language: String, suggested: [String]) -> Bool {
        if isReading(speech, suggested: suggested) { return true }
        guard speech.trimmingCharacters(in: .whitespacesAndNewlines).count >= 8 else { return false }
        let recogniser = NLLanguageRecognizer()
        recogniser.processString(speech)
        guard let (best, confidence) = recogniser.languageHypotheses(withMaximum: 1).first else { return false }
        return confidence > 0.7 && best.rawValue.hasPrefix(language)
    }

    /// True when most of the words belong to one suggested sentence.
    static func isReading(_ speech: String, suggested: [String]) -> Bool {
        let spoken = words(speech)
        guard spoken.count >= 3 else { return false }
        return suggested.contains { sentence in
            let known = Set(words(sentence))
            return Double(spoken.filter(known.contains).count) >= Double(spoken.count) * 0.7
        }
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }
}
