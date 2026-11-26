import SwiftUI

struct ContentView: View {
    @StateObject private var interpreter = Interpreter()
    @AppStorage("showOriginal") private var showOriginal = false
    @AppStorage("targetLanguage") private var language = Language.ru
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                languagePicker
                transcript
                if showOriginal && !interpreter.original.isEmpty { source }
                notices
                controls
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
                        .disabled(interpreter.state != .idle)
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .onAppear { if Keychain.apiKey.isEmpty { showSettings = true } }
        }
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
            .disabled(interpreter.state != .idle)
        }
        .foregroundStyle(.secondary)
    }

    private var transcript: some View {
        ScrollView {
            Text(interpreter.translation.isEmpty ? "Вставь наушники, нажми «Старт» и держи телефон ближе к собеседнику." : interpreter.translation)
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

    private var controls: some View {
        VStack(spacing: 12) {
            ProgressView(value: Double(interpreter.level))
                .tint(.green)
                .opacity(interpreter.state == .idle ? 0 : 1)
                .accessibilityLabel("Громкость микрофона")
            Text(status)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button { interpreter.toggle() } label: {
                Label(buttonTitle, systemImage: interpreter.state == .idle ? "mic.fill" : "stop.fill")
                    .font(.title2.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(interpreter.state == .idle ? .blue : .red)
        }
    }

    private var status: String {
        switch interpreter.state {
        case .idle: "Выключено"
        case .connecting: "Подключаюсь…"
        case .listening: "Слушаю и перевожу"
        case .finishing: "Договариваю перевод…"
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
                    Text("Распознавание оригинала оплачивается дополнительно.")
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
