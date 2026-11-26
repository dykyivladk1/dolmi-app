import Foundation
import NaturalLanguage

/// Guesses from the recognised words whether the user is the one talking. There is no voice identification: the user
/// is recognised by speaking their own language, or by reading a suggested sentence aloud.
enum Speaker {
    static func isUser(_ speech: String, language: String, suggested: [String]) -> Bool {
        let spoken = words(speech)
        if spoken.count >= 3 {
            for sentence in suggested {
                let known = Set(words(sentence))
                if Double(spoken.filter(known.contains).count) >= Double(spoken.count) * 0.7 { return true }
            }
        }
        guard speech.trimmingCharacters(in: .whitespacesAndNewlines).count >= 8 else { return false }
        let recogniser = NLLanguageRecognizer()
        recogniser.processString(speech)
        guard let (best, confidence) = recogniser.languageHypotheses(withMaximum: 1).first else { return false }
        return confidence > 0.7 && best.rawValue.hasPrefix(language)
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }
}
