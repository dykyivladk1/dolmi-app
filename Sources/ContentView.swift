import SwiftUI

struct ContentView: View {
    @StateObject private var interpreter = Interpreter()
    @AppStorage("showOriginal") private var showOriginal = false
    @AppStorage("targetLanguage") private var language = Language.ru
    @AppStorage("suggestions") private var suggest = false
    @AppStorage("partnerLanguage") private var partner = Language.de
    @AppStorage("conversationContext") private var context = ""
    @State private var showSettings = false
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                languagePicker
                modePicker
                if suggest && idle { setup }
                transcript
                if showOriginal && !interpreter.original.isEmpty && !typing { source }
                if interpreter.assisting && !idle && !typing { prompts }
                notices
                if !typing { controls }
            }
            .padding()
            .navigationTitle("Переводчик")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { interpreter.clearText() } label: { Image(systemName: "trash") }
                        .accessibilityLabel("Очистить текст")
                        .disabled(interpreter.translation.isEmpty && interpreter.original.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Настройки")
                        .disabled(!idle)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") { typing = false }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .onAppear {
                if Keychain.apiKey.isEmpty { showSettings = true }
                keepLanguagesApart()
            }
            .onChange(of: language) { keepLanguagesApart() }
        }
    }

    private var idle: Bool { interpreter.state == .idle }

    private func keepLanguagesApart() {
        if partner == language { partner = language == .de ? .en : .de }
    }

    /// The spoken language needs no choice: the model recognises it. Only the language to translate into is picked.
    private var languagePicker: some View {
        HStack {
            Text("Любой язык")
            Image(systemName: "arrow.right")
            Picker("Переводить на", selection: $language) {
                ForEach(Language.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.menu)
            .disabled(!idle)
        }
        .foregroundStyle(.secondary)
    }

    private var modePicker: some View {
        Picker("Режим", selection: $suggest) {
            Text("Только перевод").tag(false)
            Text("С подсказками").tag(true)
        }
        .pickerStyle(.segmented)
        .disabled(!idle)
    }

    /// What the suggestions are based on. Filled in before the session starts.
    private var setup: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Язык собеседника")
                Spacer()
                Picker("Язык собеседника", selection: $partner) {
                    ForEach(Language.allCases.filter { $0 != language }) { Text($0.name).tag($0) }
                }
                .pickerStyle(.menu)
            }
            TextField("О чём будет разговор? Например: хочу купить зимнюю куртку, размер M, до 80 евро.",
                      text: $context, axis: .vertical)
                .lineLimit(3...6)
                .focused($typing)
                .padding(12)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var prompts: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Что сказать").font(.headline)
                if interpreter.thinking { ProgressView().controlSize(.small) }
                Spacer()
                if interpreter.state == .listening && !interpreter.suggestions.isEmpty {
                    Button("Другие варианты") { interpreter.otherSuggestions() }
                        .font(.footnote)
                        .disabled(interpreter.thinking)
                }
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Array(interpreter.suggestions.enumerated()), id: \.offset) { _, suggestion in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(suggestion.say).font(.title3.bold())
                            Text(suggestion.pronunciation).font(.callout).foregroundStyle(.tint)
                            Text(suggestion.meaning).font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                        .textSelection(.enabled)
                    }
                }
            }
            if let problem = interpreter.suggestionProblem {
                Text(problem).font(.footnote).foregroundStyle(.orange)
            }
        }
        .frame(maxHeight: 280)
    }

    private var transcript: some View {
        ScrollView {
            Text(interpreter.translation.isEmpty ? hint : interpreter.translation)
                .font(interpreter.translation.isEmpty ? .body : .title2)
                .foregroundStyle(interpreter.translation.isEmpty ? .secondary : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .defaultScrollAnchor(.bottom)
        .frame(maxHeight: .infinity)
    }

    private var source: some View {
        ScrollView {
            Text(interpreter.original)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom)
        .frame(maxHeight: 110)
    }

    @ViewBuilder private var notices: some View {
        if let problem = interpreter.problem {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
        if interpreter.state != .idle && !interpreter.headphones {
            Label("Наушники не подключены", systemImage: "headphones")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
    }

    private var hint: String {
        suggest
            ? "Опиши разговор, вставь наушники и нажми на шар. Перевод будет в наушниках, а что ответить, появится на экране."
            : "Вставь наушники, нажми на шар и держи телефон ближе к собеседнику."
    }

    private var controls: some View {
        // Smaller while the suggestions need the room.
        let side: CGFloat = suggest && (idle || interpreter.assisting) ? 150 : 220
        return VStack(spacing: 4) {
            Button { interpreter.toggle() } label: {
                OrbView(level: interpreter.level,
                        searching: interpreter.state == .connecting || interpreter.thinking,
                        gold: interpreter.userSpeaking)
                    .frame(width: side, height: side)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(buttonTitle)
            .sensoryFeedback(.impact, trigger: idle)
            Text(status)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var status: String {
        switch interpreter.state {
        case .idle: "Нажми на шар, чтобы начать"
        case .connecting: "Подключаюсь…"
        case .listening: interpreter.userSpeaking ? "Говоришь ты" : "Слушаю · нажми, чтобы остановить"
        case .finishing: "Договариваю · нажми, чтобы прервать"
        }
    }

    private var buttonTitle: String {
        switch interpreter.state {
        case .idle: "Старт"
        case .connecting, .listening: "Стоп"
        case .finishing: "Прервать"
        }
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
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        Keychain.apiKey = apiKey
                        dismiss()
                    }
                }
            }
        }
    }
}
