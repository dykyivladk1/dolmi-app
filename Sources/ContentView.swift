import SwiftUI

/// Connects the main screen to the interpreter and the saved choices.
struct ContentView: View {
    @StateObject private var interpreter = Interpreter()
    @AppStorage("showOriginal") private var showOriginal = false
    @AppStorage("targetLanguage") private var language = Language.ru
    @AppStorage("suggestions") private var suggest = false
    @AppStorage("partnerLanguage") private var partner = Language.de
    @AppStorage("conversationContext") private var context = ""
    @State private var showSettings = false

    var body: some View {
        StageView(stage: stage, suggest: $suggest, language: $language, partner: $partner, context: $context,
                  onOrb: { interpreter.toggle() },
                  onClear: { interpreter.clearText() },
                  onSettings: { showSettings = true },
                  onOtherSuggestions: { interpreter.otherSuggestions() }) {
            OrbView(level: interpreter.level,
                    searching: interpreter.state == .connecting || interpreter.thinking,
                    gold: interpreter.userSpeaking)
        }
        .sensoryFeedback(.impact, trigger: interpreter.state == .idle)
        .sheet(isPresented: $showSettings) { SettingsView() }
        .onAppear {
            if Keychain.apiKey.isEmpty { showSettings = true }
            keepLanguagesApart()
        }
        .onChange(of: language) { keepLanguagesApart() }
    }

    private var stage: Stage {
        Stage(state: interpreter.state, translation: interpreter.translation, original: interpreter.original,
              showOriginal: showOriginal, problem: interpreter.problem, noHeadphones: !interpreter.headphones,
              assisting: interpreter.assisting, suggestions: interpreter.suggestions,
              suggestionProblem: interpreter.suggestionProblem, thinking: interpreter.thinking,
              userSpeaking: interpreter.userSpeaking, level: interpreter.level)
    }

    private func keepLanguagesApart() {
        if partner == language { partner = language == .de ? .en : .de }
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("showOriginal") private var showOriginal = false
    @AppStorage("useHeadsetMic") private var useHeadsetMic = false
    @State private var apiKey = Keychain.apiKey

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section {
                    SecureField("sk-…", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    PasteButton(payloadType: String.self) { strings in
                        if let first = strings.first { apiKey = first.trimmingCharacters(in: .whitespacesAndNewlines) }
                    }
                } header: {
                    Text("Ключ OpenAI")
                } footer: {
                    Text("Хранится только в связке ключей этого iPhone. Перевод стоит около $0,034 за минуту (≈ $2 в час).")
                }
                Section {
                    Toggle("Показывать оригинал", isOn: $showOriginal)
                } footer: {
                    Text("Распознавание оригинала оплачивается дополнительно (≈ $0,017 за минуту). В режиме с подсказками оно включено всегда.")
                }
                Section {
                    Toggle("Микрофон наушников", isOn: $useHeadsetMic)
                } footer: {
                    Text("Выключено: слушает микрофон iPhone, он лучше ловит собеседника. Включено: слушают наушники, качество звука по Bluetooth станет хуже.")
                }
                }
                .listRowBackground(Color.white.opacity(0.07))
            }
            .scrollContentBackground(.hidden)
            .background { Aurora() }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        Keychain.apiKey = apiKey
                        dismiss()
                    }
                }
            }
        }
        .fontDesign(.rounded)
        .tint(Theme.cyan)
        .presentationBackground(Theme.night)
    }
}
