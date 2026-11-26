import SwiftUI

enum SessionState {
    case idle, connecting, listening, finishing
}

/// Everything the main screen shows. A plain value, so the screen does not depend on a running session.
struct Stage {
    var state = SessionState.idle
    var translation = ""
    var original = ""
    var showOriginal = false
    var problem: String?
    var noHeadphones = false
    var assisting = false
    var suggestions: [Suggestion] = []
    var suggestionProblem: String?
    var thinking = false
    var userSpeaking = false
    var level: Float = 0
}

/// The main screen, built around the orb.
struct StageView<Orb: View>: View {
    var stage: Stage
    @Binding var suggest: Bool
    @Binding var language: Language
    @Binding var partner: Language
    @Binding var context: String
    var onOrb: () -> Void
    var onClear: () -> Void
    var onSettings: () -> Void
    var onOtherSuggestions: () -> Void
    @ViewBuilder var orb: () -> Orb

    @FocusState private var typing: Bool
    @Namespace private var modeHighlight

    private var idle: Bool { stage.state == .idle }
    private var accent: Color { Theme.accent(gold: stage.userSpeaking) }
    /// Nothing to read yet: the orb takes the middle of the screen.
    private var hero: Bool { idle && !suggest && stage.translation.isEmpty }
    private var showsPrompts: Bool { stage.assisting && !idle }

    var body: some View {
        GeometryReader { screen in
            VStack(spacing: 14) {
                topBar
                if idle {
                    languageCapsule
                    modeSwitch
                } else {
                    sessionChip
                }
                if idle && suggest { setup }
                if stage.translation.isEmpty {
                    emptyMiddle
                } else if !typing {
                    transcript
                } else {
                    Spacer(minLength: 0)
                }
                if showsPrompts { prompts.frame(maxHeight: screen.size.height * 0.40) }
                if !typing {
                    notices
                    orbButton(side: orbSide(screen.size.height))
                    caption
                    // Before the first session the orb floats in the middle of the free room.
                    if idle && stage.translation.isEmpty { Spacer(minLength: 0) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
            .frame(width: screen.size.width, height: screen.size.height)
        }
        .background {
            Aurora(gold: stage.userSpeaking, level: Double(stage.level))
                .onTapGesture { typing = false }
        }
        .fontDesign(.rounded)
        .foregroundStyle(.white)
        .tint(accent)
        .animation(.smooth(duration: 0.45), value: stage.state)
        .animation(.smooth(duration: 0.35), value: suggest)
        .animation(.smooth(duration: 0.35), value: stage.suggestions)
    }

    // MARK: - Top

    private var topBar: some View {
        HStack {
            roundButton("trash", label: "Очистить текст", action: onClear)
                .disabled(stage.translation.isEmpty && stage.original.isEmpty)
            Spacer()
            Text("Переводчик")
                .font(.headline)
            Spacer()
            roundButton("slider.horizontal.3", label: "Настройки", action: onSettings)
                .disabled(!idle)
        }
    }

    private func roundButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 42, height: 42)
                .glass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .modifier(DimWhenDisabled())
    }

    /// The spoken language needs no choice: the model recognises it.
    private var languageCapsule: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .foregroundStyle(accent)
            Text("Любой язык")
                .foregroundStyle(.white.opacity(0.65))
            Image(systemName: "arrow.right")
                .font(.footnote.bold())
                .foregroundStyle(.white.opacity(0.4))
            languageMenu("Переводить на", selection: $language, from: Language.allCases)
        }
        .font(.callout.weight(.medium))
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .glass(Capsule())
    }

    private func languageMenu(_ title: String, selection: Binding<Language>, from languages: [Language]) -> some View {
        Menu {
            Picker(title, selection: selection) {
                ForEach(languages) { Text($0.name).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selection.wrappedValue.name).fontWeight(.semibold)
                Image(systemName: "chevron.up.chevron.down").font(.caption2.bold())
            }
            .foregroundStyle(accent)
        }
        .accessibilityLabel(title)
    }

    private var modeSwitch: some View {
        HStack(spacing: 4) {
            mode("Только перевод", symbol: "headphones", value: false)
            mode("С подсказками", symbol: "sparkles", value: true)
        }
        .padding(4)
        .glass(Capsule())
    }

    private func mode(_ title: String, symbol: String, value: Bool) -> some View {
        let selected = suggest == value
        return Button {
            typing = false
            suggest = value
        } label: {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(selected ? 1 : 0.55))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background {
                    if selected {
                        Capsule()
                            .fill(Theme.flow(gold: false))
                            .shadow(color: Theme.blue.opacity(0.55), radius: 10)
                            .matchedGeometryEffect(id: "mode", in: modeHighlight)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Replaces the choices while a session runs.
    private var sessionChip: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(accent)
                .frame(width: 8, height: 8)
                .shadow(color: accent, radius: 6)
            Text(stage.assisting ? "\(language.name) ⇄ \(partner.name)" : "Любой язык → \(language.name)")
                .font(.footnote.weight(.semibold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glass(Capsule())
    }

    /// What the suggestions are based on. Filled in before the session starts.
    private var setup: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "person.wave.2.fill")
                    .foregroundStyle(accent)
                Text("Язык собеседника")
                Spacer()
                languageMenu("Язык собеседника", selection: $partner,
                             from: Language.allCases.filter { $0 != language })
            }
            .font(.callout.weight(.medium))
            Rectangle()
                .fill(.white.opacity(0.10))
                .frame(height: 1)
            TextField("", text: $context,
                      prompt: Text("О чём будет разговор? Например: хочу купить зимнюю куртку, размер M, до 80 евро.")
                          .foregroundColor(.white.opacity(0.45)),
                      axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(3...6)
                .focused($typing)
                .accessibilityLabel("О чём будет разговор")
            if typing {
                HStack {
                    Spacer()
                    Button("Готово") { typing = false }
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(accent)
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .glassCard()
    }

    // MARK: - Middle

    @ViewBuilder private var emptyMiddle: some View {
        if idle || stage.assisting {
            Spacer(minLength: 0)
        } else {
            Spacer(minLength: 0)
            Text("Говорите, перевод появится здесь")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.4))
                .multilineTextAlignment(.center)
            Spacer(minLength: 0)
        }
    }

    private var transcript: some View {
        VStack(spacing: 10) {
            ScrollView {
                Text(stage.translation)
                    .font(.system(size: showsPrompts ? 20 : 27, weight: .medium, design: .rounded))
                    .lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 24)
                    .textSelection(.enabled)
            }
            .defaultScrollAnchor(.bottom)
            // Older lines fade into the dark.
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.22)],
                               startPoint: .top, endPoint: .bottom)
            }
            if stage.showOriginal && !stage.original.isEmpty {
                ScrollView {
                    Text(stage.original)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(.bottom)
                .frame(maxHeight: showsPrompts ? 36 : 72)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var prompts: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                Text("ЧТО СКАЗАТЬ").kerning(1.2)
                if stage.thinking { ProgressView().controlSize(.small) }
                Spacer()
                if stage.state == .listening && !stage.suggestions.isEmpty {
                    Button(action: onOtherSuggestions) {
                        Label("Другие", systemImage: "arrow.clockwise")
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .glass(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Другие варианты")
                    .disabled(stage.thinking)
                    .modifier(DimWhenDisabled())
                }
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(accent)
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Array(stage.suggestions.enumerated()), id: \.offset) { index, suggestion in
                        card(suggestion, best: index == 0)
                    }
                    if stage.suggestions.isEmpty {
                        Text(stage.thinking ? "Подбираю, что сказать…" : "Слушаю собеседника…")
                            .font(.callout)
                            .foregroundStyle(.white.opacity(0.5))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .glassCard()
                    }
                }
            }
            if let problem = stage.suggestionProblem {
                Text(problem).font(.footnote).foregroundStyle(Theme.warning)
            }
        }
    }

    private func card(_ suggestion: Suggestion, best: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(suggestion.say)
                .font(best ? .title2.weight(.bold) : .headline)
            Text(suggestion.pronunciation)
                .font(.callout)
                .foregroundStyle(accent)
            Text(suggestion.meaning)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.55))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .padding(16)
        .glassCard(edge: best ? Theme.flow(gold: stage.userSpeaking) : nil)
    }

    // MARK: - Bottom

    @ViewBuilder private var notices: some View {
        if let problem = stage.problem {
            notice(problem, symbol: "exclamationmark.triangle.fill")
        }
        if !idle && stage.noHeadphones {
            notice("Наушники не подключены", symbol: "headphones")
        }
    }

    private func notice(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.footnote.weight(.medium))
            .foregroundStyle(Theme.warning)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glass(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// The size of the orb's view; the sphere itself fills about two thirds of it.
    private func orbSide(_ height: CGFloat) -> CGFloat {
        if hero { return min(380, height * 0.46) }
        if showsPrompts { return min(160, height * 0.19) }
        if idle { return min(stage.translation.isEmpty ? 260 : 220, height * 0.30) }
        return min(270, height * 0.32)
    }

    private func orbButton(side: CGFloat) -> some View {
        Button {
            typing = false
            onOrb()
        } label: {
            orb()
                .frame(width: side, height: side)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(buttonTitle)
        // The halo around the sphere may overlap its neighbours.
        .padding(.vertical, -side * 0.07)
    }

    private var caption: some View {
        VStack(spacing: 6) {
            Text(status)
                .font(hero ? .title2.weight(.semibold) : .subheadline.weight(.medium))
                .foregroundStyle(hero ? .white : .white.opacity(0.65))
                .contentTransition(.opacity)
            if idle && stage.translation.isEmpty {
                Text(suggest
                    ? "Перевод будет в наушниках, а что ответить, появится на экране."
                    : "Вставь наушники и держи телефон ближе к собеседнику.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var status: String {
        switch stage.state {
        case .idle: "Нажми на шар"
        case .connecting: "Подключаюсь…"
        case .listening: stage.userSpeaking ? "Говоришь ты" : "Слушаю · нажми, чтобы остановить"
        case .finishing: "Договариваю · нажми, чтобы прервать"
        }
    }

    private var buttonTitle: String {
        switch stage.state {
        case .idle: "Старт"
        case .connecting, .listening: "Стоп"
        case .finishing: "Прервать"
        }
    }
}

private struct DimWhenDisabled: ViewModifier {
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        content.opacity(enabled ? 1 : 0.35)
    }
}
