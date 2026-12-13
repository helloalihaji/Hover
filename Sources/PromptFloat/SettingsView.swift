import SwiftUI

enum SettingsPage: Int, CaseIterable, Identifiable {
    case general
    case languages
    case prompts

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .languages: return "Languages"
        case .prompts: return "Prompt Tabs"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .languages: return "globe"
        case .prompts: return "sparkles"
        }
    }

    var badgeColor: Color {
        switch self {
        case .general: return Color(nsColor: .systemBlue)
        case .languages: return Color(nsColor: .systemTeal)
        case .prompts: return Color(nsColor: .systemPurple)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var sidebarNamespace
    @Namespace private var providerNamespace
    @Namespace private var themeNamespace

    @State private var apiKeys: [AIProvider: String]
    @State private var revealedProviders: Set<AIProvider> = []
    @State private var selectedID: UUID?
    @State private var keyStatus: [AIProvider: String] = [:]
    @State private var recentlySavedProvider: AIProvider?
    @State private var showResetConfirmation = false
    @State private var showModelWheelPopover = false
    @State private var selectedPage: SettingsPage

    // Tactile vertical drag-and-drop & progressive disclosure state for Prompt Tabs
    @State private var hoveredPromptID: UUID?
    @State private var deletingPromptIDs: Set<UUID> = []
    @State private var draggingPromptID: UUID?
    @State private var draggingPromptOffsetY: CGFloat = 0
    @State private var dragPromptCompensationY: CGFloat = 0

    private static let presetSymbols: [String] = [
        "sparkles",
        "wand.and.stars",
        "pencil.and.outline",
        "list.bullet.rectangle",
        "text.bubble",
        "globe",
        "chevron.left.forwardslash.chevron.right",
        "lightbulb"
    ]

    init(state: AppState, initialPage: SettingsPage = .general) {
        self.state = state
        _apiKeys = State(initialValue: Dictionary(
            uniqueKeysWithValues: AIProvider.allCases.map { ($0, state.currentAPIKey(for: $0)) }
        ))
        _selectedID = State(initialValue: state.selectedPromptID)
        _selectedPage = State(initialValue: initialPage)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 760, height: 550)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Sidebar (macOS System Settings Style)

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(nsColor: .systemBlue), Color(nsColor: .systemIndigo)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Hover")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Settings")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 16)
            .padding(.bottom, 12)

            ForEach(SettingsPage.allCases) { page in
                sidebarRow(page)
            }

            Spacer()

            activeStatusCard
                .padding(.horizontal, 4)
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 10)
        .frame(width: 200)
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(0.03))
    }

    private func sidebarRow(_ page: SettingsPage) -> some View {
        let isSelected = selectedPage == page
        return Button {
            if !isSelected {
                let dir: CuelumeDirection = page.rawValue > selectedPage.rawValue ? .forward : .back
                HapticsEngine.lightTap()
                CuelumeEngine.shared.play(.navigate, options: CuelumePlayOptions(emphasis: .subtle, direction: dir))
            }
            withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                selectedPage = page
            }
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(page.badgeColor)
                    Image(systemName: page.symbol)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 22, height: 22)

                Text(page.title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)

                Spacer(minLength: 0)

                if page == .languages && !state.responseLanguages.isEmpty {
                    Text("\(state.responseLanguages.count)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(
                            Capsule()
                                .fill(isSelected ? Color.white.opacity(0.24) : Color.primary.opacity(0.08))
                        )
                        .foregroundStyle(isSelected ? Color.white : Color.secondary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.accentColor)
                        .matchedGeometryEffect(id: "sidebarHighlight", in: sidebarNamespace)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: 7, hoverOpacity: isSelected ? 0 : 0.06))
    }

    private var activeStatusCard: some View {
        let isConfigured = state.configuredProviders.contains(state.provider)
        let activeModelTitle = state.provider.models.first(where: { $0.id == state.model })?.title ?? state.model

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isConfigured ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(isConfigured ? "Ready" : "API Key Needed")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isConfigured ? Color.primary : Color.orange)
                Spacer()
            }

            Text("\(state.provider.title) · \(activeModelTitle)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }

    // MARK: - Detail Pane

    @ViewBuilder
    private var detailPane: some View {
        switch selectedPage {
        case .general:
            generalPage
        case .languages:
            languagesPage
        case .prompts:
            promptsPage
        }
    }

    // MARK: - General Page

    private var generalPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                pageHeader(
                    title: "General",
                    subtitle: "Choose your active AI provider and model, and manage API keys stored locally on this Mac."
                )

                settingsSection(title: "AI Model") {
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            settingsRowLabel(
                                title: "Provider",
                                subtitle: state.provider.companyName
                            )
                            Spacer()
                            HStack(spacing: 5) {
                                ForEach(AIProvider.allCases) { provider in
                                    providerPill(provider)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        Divider()
                            .padding(.leading, 14)

                        HStack(spacing: 12) {
                            let selectedModelOption = state.provider.models.first(where: { $0.id == state.model })
                            settingsRowLabel(
                                title: "Model",
                                subtitle: selectedModelOption?.detail ?? "Default model for \(state.provider.title)"
                            )
                            Spacer()

                            if state.provider.supportsImages(model: state.model) {
                                Text("Vision")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.primary.opacity(0.07), in: Capsule())
                            }

                            Button {
                                showModelWheelPopover.toggle()
                            } label: {
                                HStack(spacing: 6) {
                                    Text(selectedModelOption?.title ?? state.model)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 10)
                                .frame(width: 196, height: 27)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color.primary.opacity(0.06))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.11), lineWidth: 1)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(HoverButtonStyle(cornerRadius: 7, hoverOpacity: 0.08))
                            .background {
                                ScrollWheelCatcher(thresholdPrecise: 16, cooldown: 0.105) { step in
                                    let models = state.provider.models
                                    guard models.count > 1 else { return }
                                    let currentIdx = models.firstIndex(where: { $0.id == state.model }) ?? 0
                                    let nextIdx = max(0, min(models.count - 1, currentIdx + step))
                                    if nextIdx != currentIdx {
                                        CuelumeEngine.shared.play(
                                            .select,
                                            options: CuelumePlayOptions(
                                                emphasis: .subtle,
                                                direction: step > 0 ? .forward : .back
                                            )
                                        )
                                        withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                                            state.setModel(models[nextIdx].id)
                                        }
                                    }
                                }
                            }
                            .popover(isPresented: $showModelWheelPopover, arrowEdge: .bottom) {
                                CenterLockedWheelPicker(
                                    header: "\(state.provider.title) Models",
                                    options: state.provider.models.map { model in
                                        WheelPickerOption(
                                            id: model.id,
                                            title: model.title,
                                            subtitle: model.detail,
                                            badge: state.provider.supportsImages(model: model.id) ? "Vision" : ""
                                        )
                                    },
                                    initialID: state.model,
                                    origin: .topTrailing,
                                    width: 265,
                                    rowHeight: 38
                                ) { chosenModelID in
                                    state.setModel(chosenModelID)
                                    showModelWheelPopover = false
                                }
                            }
                            .help("Click to open center-locked picker or scroll wheel to step models")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }

                settingsSection(
                    title: "API Keys",
                    footer: "Keys are saved locally in Application Support without macOS Keychain prompts."
                ) {
                    VStack(spacing: 0) {
                        ForEach(Array(AIProvider.allCases.enumerated()), id: \.element.id) { index, provider in
                            if index > 0 {
                                Divider()
                                    .padding(.leading, 46)
                            }
                            providerKeyRow(for: provider)
                        }
                    }
                }

                soundSettingsSection

                settingsSection(title: "Shortcuts & Window") {
                    VStack(spacing: 0) {
                        shortcutRow(title: "Toggle Hover Window", shortcut: "⌃ ⌥ Space")
                        Divider().padding(.leading, 14)
                        shortcutRow(title: "New Conversation", shortcut: "⌃ N")
                        Divider().padding(.leading, 14)
                        shortcutRow(title: "Reset Window to Default Size", shortcut: "Double-click window edge")
                    }
                }
            }
            .padding(22)
        }
    }

    private var soundSettingsSection: some View {
        settingsSection(
            title: "Sound & Haptics",
            footer: state.soundTheme.subtitle
        ) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    settingsRowLabel(
                        title: "Interaction Sounds",
                        subtitle: "Live-synthesized Cuelume acoustics paired with trackpad haptics"
                    )
                    Spacer()
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { state.soundEnabled },
                            set: { enabled in
                                HapticsEngine.lightTap()
                                state.setSoundEnabled(enabled)
                            }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().padding(.leading, 14)

                HStack(spacing: 12) {
                    settingsRowLabel(
                        title: "Sound Material",
                        subtitle: "Same 14 interface cues rendered in different physical materials"
                    )
                    Spacer()
                    HStack(spacing: 5) {
                        ForEach(CuelumeTheme.allCases) { theme in
                            soundThemePill(theme)
                        }
                    }
                    .opacity(state.soundEnabled ? 1.0 : 0.48)
                    .disabled(!state.soundEnabled)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().padding(.leading, 14)

                HStack(spacing: 12) {
                    settingsRowLabel(
                        title: "Volume",
                        subtitle: "\(Int((state.soundVolume * 100).rounded()))%"
                    )
                    Spacer()
                    Image(systemName: "speaker.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { state.soundVolume },
                            set: { state.setSoundVolume($0) }
                        ),
                        in: 0.0...1.0,
                        onEditingChanged: { editing in
                            if !editing && state.soundEnabled {
                                HapticsEngine.selection()
                                CuelumeEngine.shared.play(.select, options: CuelumePlayOptions(emphasis: .subtle))
                            }
                        }
                    )
                    .frame(width: 155)
                    .disabled(!state.soundEnabled)
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    private func soundThemePill(_ theme: CuelumeTheme) -> some View {
        let isSelected = state.soundTheme == theme
        return Button {
            HapticsEngine.lightTap()
            withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                state.setSoundTheme(theme, preview: true)
            }
        } label: {
            Text(theme.title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.accentColor)
                            .matchedGeometryEffect(id: "activeSoundThemePill", in: themeNamespace)
                    } else {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    }
                }
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: 6, hoverOpacity: isSelected ? 0 : 0.08))
        .help(theme.subtitle)
    }

    // MARK: - Languages Page

    private var languagesPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    pageHeader(
                        title: "Response Languages",
                        subtitle: "Selected languages appear as quick-switch pills (EN, PR, VI…) at the bottom of the Hover bar."
                    )
                    Spacer()
                    if !state.responseLanguages.isEmpty {
                        Button {
                            state.saveResponseLanguages([])
                        } label: {
                            Text("Clear All")
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                settingsSection(
                    title: "Available Languages",
                    footer: "Changes take effect immediately. Click any language badge in the Hover bar to force responses in that language."
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: state.responseLanguages.isEmpty ? "text.bubble" : "checkmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(state.responseLanguages.isEmpty ? Color.secondary : Color.accentColor)
                            Text(languageSummaryText)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                        }

                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 8),
                                GridItem(.flexible(), spacing: 8),
                                GridItem(.flexible(), spacing: 8)
                            ],
                            spacing: 8
                        ) {
                            ForEach(AIResponseLanguage.allCases) { language in
                                languageToggleButton(for: language)
                            }
                        }
                    }
                    .padding(14)
                }
            }
            .padding(22)
        }
    }

    private func providerPill(_ provider: AIProvider) -> some View {
        let isSelected = state.provider == provider
        let hasKey = state.configuredProviders.contains(provider)

        return Button {
            if !isSelected {
                let all = AIProvider.allCases
                let prevIdx = all.firstIndex(of: state.provider) ?? 0
                let nextIdx = all.firstIndex(of: provider) ?? 0
                HapticsEngine.lightTap()
                CuelumeEngine.shared.play(
                    .select,
                    options: CuelumePlayOptions(direction: nextIdx > prevIdx ? .forward : .back)
                )
            }
            withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                state.setProvider(provider)
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(hasKey ? Color.green : (isSelected ? Color.white.opacity(0.6) : Color.secondary.opacity(0.35)))
                    .frame(width: 6, height: 6)
                Text(provider.title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.accentColor)
                        .matchedGeometryEffect(id: "activeProviderPill", in: providerNamespace)
                } else {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                }
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: 6, hoverOpacity: isSelected ? 0 : 0.08))
    }

    private func providerKeyRow(for provider: AIProvider) -> some View {
        let isConfigured = state.configuredProviders.contains(provider)
        let currentDraft = (apiKeys[provider] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let savedKey = state.currentAPIKey(for: provider)
        let hasUnsavedChange = currentDraft != savedKey
        let isRevealed = revealedProviders.contains(provider)

        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(providerColor(for: provider).opacity(0.16))
                Image(systemName: provider.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(providerColor(for: provider))
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(provider.title)
                        .font(.system(size: 12, weight: .medium))
                    if state.provider == provider {
                        Text("Active")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                    }
                }

                Text(keyStatus[provider] ?? (isConfigured ? "Configured · \(provider.endpointHost)" : provider.endpointHost))
                    .font(.system(size: 10))
                    .foregroundStyle(isConfigured ? Color.green : Color.secondary)
                    .lineLimit(1)
            }
            .frame(width: 136, alignment: .leading)

            HStack(spacing: 6) {
                Group {
                    if isRevealed {
                        TextField(provider.keyPlaceholder, text: apiKeyBinding(for: provider))
                    } else {
                        SecureField(provider.keyPlaceholder, text: apiKeyBinding(for: provider))
                    }
                }
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit {
                    saveKey(for: provider)
                }

                Button {
                    if isRevealed {
                        revealedProviders.remove(provider)
                    } else {
                        revealedProviders.insert(provider)
                    }
                } label: {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help(isRevealed ? "Hide API Key" : "Show API Key")

                if !currentDraft.isEmpty {
                    Button {
                        apiKeys[provider] = ""
                        saveKey(for: provider)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .help("Clear API Key")
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )

            Button {
                saveKey(for: provider)
            } label: {
                let isJustSaved = recentlySavedProvider == provider
                HStack(spacing: 4) {
                    if isJustSaved {
                        AnimatedStrokeCheckmark(isChecked: true, size: 9.5, lineWidth: 1.6)
                    }
                    Text(hasUnsavedChange ? "Save" : (isConfigured ? "Saved" : "Save"))
                        .font(.system(size: 11, weight: .medium))
                }
                .frame(width: isJustSaved ? 62 : 52, height: 25)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hasUnsavedChange ? Color.accentColor : Color.primary.opacity(0.07))
                )
                .foregroundStyle(hasUnsavedChange ? Color.white : (isJustSaved ? Color(red: 0.30, green: 0.85, blue: 0.52) : Color.secondary))
                .animation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion), value: isJustSaved)
            }
            .buttonStyle(HoverButtonStyle(cornerRadius: 6, hoverOpacity: 0.10))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func languageToggleButton(for language: AIResponseLanguage) -> some View {
        let isSelected = state.responseLanguages.contains(language)
        return Button {
            var updated = Set(state.responseLanguages)
            if isSelected {
                HapticsEngine.lightTap()
                CuelumeEngine.shared.play(.toggle, options: CuelumePlayOptions(emphasis: .subtle, direction: .back))
                updated.remove(language)
            } else {
                HapticsEngine.mediumTap()
                CuelumeEngine.shared.play(.toggle, options: CuelumePlayOptions(emphasis: .subtle, direction: .forward))
                updated.insert(language)
            }
            withAnimation(MotionCurves.resolved(MotionCurves.overshoot, reduceMotion: reduceMotion)) {
                state.saveResponseLanguages(updated)
            }
        } label: {
            HStack(spacing: 7) {
                Text(language.code)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .frame(width: 24, height: 19)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.08))
                    )
                    .foregroundStyle(isSelected ? Color.white : Color.secondary)

                Text(language.name)
                    .font(.system(size: 11.5, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 2)

                ZStack {
                    Circle()
                        .strokeBorder(
                            isSelected ? Color.accentColor : Color.secondary.opacity(0.38),
                            lineWidth: 1.25
                        )
                        .background(
                            Circle().fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                        )
                        .frame(width: 14, height: 14)

                    AnimatedStrokeCheckmark(
                        isChecked: isSelected,
                        size: 8.5,
                        lineWidth: 1.55,
                        color: Color.accentColor
                    )
                    .opacity(isSelected ? 1 : 0)
                }
                .scaleEffect(isSelected || reduceMotion ? 1.0 : 0.92)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.11) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.06),
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: 7, hoverOpacity: 0.06))
    }

    private var languageSummaryText: String {
        if state.responseLanguages.isEmpty {
            return "No language filter enabled — AI responds in the language of your prompt."
        }
        let names = state.responseLanguages.map { "\($0.name) (\($0.code))" }.joined(separator: ", ")
        return "Shown in bottom bar: \(names)"
    }

    private func shortcutRow(title: String, shortcut: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
            Spacer()
            Text(shortcut)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // MARK: - Prompts Page

    private var promptsPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                pageHeader(
                    title: "Prompt Tabs",
                    subtitle: "Customize the action tabs in the Hover bar. Right-click any tab for quick edits."
                )
                Spacer()
                HStack(spacing: 8) {
                    Button {
                        CuelumeEngine.shared.play(.warning, options: CuelumePlayOptions(emphasis: .subtle))
                        showResetConfirmation = true
                    } label: {
                        Text("Reset Defaults")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        HapticsEngine.mediumTap()
                        CuelumeEngine.shared.play(.tap)
                        withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                            let created = state.addPrompt()
                            selectedID = created.id
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                            Text("New Tab")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(HoverButtonStyle(cornerRadius: 6, hoverOpacity: 0.14))
                }
            }

            HStack(alignment: .top, spacing: 14) {
                promptListColumn
                promptEditorColumn
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(22)
        .confirmationDialog(
            "Reset all prompt tabs to the built-in defaults?",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Reset to Defaults", role: .destructive) {
                HapticsEngine.mediumTap()
                CuelumeEngine.shared.play(.success, options: CuelumePlayOptions(emphasis: .subtle))
                withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                    state.resetPrompts()
                    selectedID = state.selectedPromptID
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Custom prompt tabs and edits will be replaced by Ask, Simplify, Polish, and Summarize.")
        }
    }

    private var promptListColumn: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(state.prompts) { prompt in
                        DisintegratingRowContainer(
                            isDeleting: deletingPromptIDs.contains(prompt.id),
                            onFinishDelete: {
                                deletingPromptIDs.remove(prompt.id)
                                state.deletePrompt(prompt.id)
                                selectedID = state.selectedPromptID
                            }
                        ) {
                            promptSidebarItem(prompt)
                        }
                    }
                }
                .padding(8)
            }

            Divider()

            HStack(spacing: 6) {
                Button {
                    HapticsEngine.mediumTap()
                    CuelumeEngine.shared.play(.tap)
                    withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                        let created = state.addPrompt()
                        selectedID = created.id
                    }
                } label: {
                    Label("Add", systemImage: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                }
                .buttonStyle(HoverButtonStyle(cornerRadius: 5, hoverOpacity: 0.08))
                .foregroundStyle(.secondary)

                Spacer()

                if let targetID = selectedID ?? state.prompts.first?.id, state.prompts.count > 1 {
                    Button {
                        guard !deletingPromptIDs.contains(targetID) else { return }
                        deletingPromptIDs.insert(targetID)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(.red.opacity(0.85))
                            .frame(width: 24, height: 22)
                    }
                    .buttonStyle(HoverButtonStyle(cornerRadius: 5, hoverOpacity: 0.09))
                    .help("Delete selected prompt tab")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .frame(width: 176)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }

    private func promptSidebarItem(_ prompt: PromptTab) -> some View {
        let currentSelection = selectedID ?? state.selectedPromptID
        let isSelected = currentSelection == prompt.id
        let isActiveInComposer = state.selectedPromptID == prompt.id
        let isHovered = hoveredPromptID == prompt.id
        let isDraggingThis = draggingPromptID == prompt.id
        let isSiblingDragging = draggingPromptID != nil && !isDraggingThis
        let canReorder = state.prompts.count > 1

        return HStack(spacing: 7) {
            Image(systemName: prompt.symbol.isEmpty ? "sparkles" : prompt.symbol)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 20, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isSelected ? Color.white.opacity(0.2) : Color.primary.opacity(0.07))
                )

            Text(prompt.name.isEmpty ? "Untitled" : prompt.name)
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .lineLimit(1)

            Spacer(minLength: 2)

            // Progressive disclosure: drag grip & inline delete glide out smoothly on hover
            HStack(spacing: 4) {
                if state.prompts.count > 1 {
                    Button {
                        guard !deletingPromptIDs.contains(prompt.id) else { return }
                        deletingPromptIDs.insert(prompt.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .frame(width: 16, height: 16)
                            .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                    }
                    .buttonStyle(HoverButtonStyle(cornerRadius: 4, hoverOpacity: 0.14))
                    .help("Remove tab")
                }

                if canReorder {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.75) : Color.secondary.opacity(0.7))
                        .frame(width: 12)
                }
            }
            .frame(maxWidth: (isHovered || isDraggingThis) ? 34 : 0, alignment: .trailing)
            .opacity((isHovered || isDraggingThis) ? 1 : 0)
            .clipped()

            if isActiveInComposer && !isHovered && !isDraggingThis {
                Circle()
                    .fill(isSelected ? Color.white : Color.accentColor)
                    .frame(width: 6, height: 6)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background {
            if isDraggingThis {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? Color.accentColor.opacity(0.88) : Color.primary.opacity(0.09))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
                    }
            } else {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.055) : Color.clear))
            }
        }
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .scaleEffect(
            reduceMotion
                ? 1.0
                : (isDraggingThis ? 1.015 : (isSiblingDragging ? 0.994 : 1.0))
        )
        .opacity(isSiblingDragging ? 0.82 : 1.0)
        .shadow(
            color: .black.opacity(isDraggingThis ? 0.24 : 0),
            radius: isDraggingThis ? 8 : 0,
            x: 0,
            y: isDraggingThis ? 3 : 0
        )
        // Strict vertical axis lock: x is locked to 0 to eliminate horizontal wobble
        .offset(x: 0, y: isDraggingThis ? draggingPromptOffsetY : 0)
        .zIndex(isDraggingThis ? 20 : 0)
        .animation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion), value: isHovered)
        .animation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion), value: isDraggingThis)
        .onHover { hovering in
            if hovering {
                hoveredPromptID = prompt.id
            } else if hoveredPromptID == prompt.id {
                hoveredPromptID = nil
            }
        }
        .onTapGesture {
            if currentSelection != prompt.id {
                HapticsEngine.lightTap()
            }
            withAnimation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion)) {
                selectedID = prompt.id
                state.selectPrompt(prompt.id)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    guard canReorder else { return }
                    if draggingPromptID == nil {
                        draggingPromptID = prompt.id
                        selectedID = prompt.id
                        state.selectPrompt(prompt.id)
                        draggingPromptOffsetY = 0
                        dragPromptCompensationY = 0
                        HapticsEngine.mediumTap()
                    }
                    guard draggingPromptID == prompt.id else { return }
                    handleVerticalPromptDrag(promptID: prompt.id, rawDeltaY: value.translation.height)
                }
                .onEnded { _ in
                    guard draggingPromptID == prompt.id else { return }
                    HapticsEngine.lightTap()
                    withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                        draggingPromptID = nil
                        draggingPromptOffsetY = 0
                        dragPromptCompensationY = 0
                    }
                }
        )
    }

    private func handleVerticalPromptDrag(promptID: UUID, rawDeltaY: CGFloat) {
        guard let currentIndex = state.prompts.firstIndex(where: { $0.id == promptID }) else { return }
        var effectiveY = rawDeltaY - dragPromptCompensationY
        let rowStride: CGFloat = 36

        if effectiveY > rowStride * 0.52, currentIndex + 1 < state.prompts.count {
            withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                _ = state.movePrompt(id: promptID, toIndex: currentIndex + 1)
            }
            dragPromptCompensationY += rowStride
            effectiveY -= rowStride
            HapticsEngine.selection()
            CuelumeEngine.shared.play(.select, options: CuelumePlayOptions(emphasis: .subtle, direction: .forward))
        } else if effectiveY < -rowStride * 0.52, currentIndex - 1 >= 0 {
            withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                _ = state.movePrompt(id: promptID, toIndex: currentIndex - 1)
            }
            dragPromptCompensationY -= rowStride
            effectiveY += rowStride
            HapticsEngine.selection()
            CuelumeEngine.shared.play(.select, options: CuelumePlayOptions(emphasis: .subtle, direction: .back))
        }

        draggingPromptOffsetY = effectiveY
    }

    @ViewBuilder
    private var promptEditorColumn: some View {
        if let id = selectedID ?? state.prompts.first?.id,
           let prompt = state.prompts.first(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 12) {
                settingsSection(title: "Tab Identity") {
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            Text("Name")
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 52, alignment: .leading)

                            TextField("Tab title", text: binding(for: prompt, keyPath: \.name))
                                .textFieldStyle(.plain)
                                .font(.system(size: 12))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.primary.opacity(0.05))
                                )
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)

                        Divider().padding(.leading, 12)

                        HStack(spacing: 12) {
                            Text("Icon")
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 52, alignment: .leading)

                            HStack(spacing: 5) {
                                ForEach(Self.presetSymbols, id: \.self) { symbol in
                                    let isCurrent = prompt.symbol == symbol
                                    Button {
                                        if !isCurrent {
                                            HapticsEngine.lightTap()
                                            CuelumeEngine.shared.play(.select, options: CuelumePlayOptions(emphasis: .subtle))
                                        }
                                        withAnimation(MotionCurves.resolved(MotionCurves.overshoot, reduceMotion: reduceMotion)) {
                                            var updated = prompt
                                            updated.symbol = symbol
                                            state.updatePrompt(updated)
                                        }
                                    } label: {
                                        Image(systemName: symbol)
                                            .font(.system(size: 11, weight: .medium))
                                            .frame(width: 24, height: 22)
                                            .background(
                                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                    .fill(isCurrent ? Color.accentColor : Color.primary.opacity(0.06))
                                            )
                                            .foregroundStyle(isCurrent ? Color.white : Color.primary)
                                            .scaleEffect(isCurrent && !reduceMotion ? 1.05 : 1.0)
                                    }
                                    .buttonStyle(HoverButtonStyle(cornerRadius: 5, hoverOpacity: isCurrent ? 0 : 0.08))
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                    }
                }

                settingsSection(
                    title: "System Instructions",
                    footer: "Sent as the system prompt whenever \(prompt.name.isEmpty ? "this tab" : "\"\(prompt.name)\"") is selected."
                ) {
                    TextEditor(text: binding(for: prompt, keyPath: \.prompt))
                        .font(.system(size: 12.5))
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .frame(maxWidth: .infinity, minHeight: 195, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            Text("Select a prompt tab to edit.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Reusable Apple Settings Components

    private func pageHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 18, weight: .semibold))
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }

    private func settingsSection<Content: View>(
        title: String,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 2)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.075), lineWidth: 1)
                )

            if let footer {
                Text(footer)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)
            }
        }
    }

    private func settingsRowLabel(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
    }

    private func providerColor(for provider: AIProvider) -> Color {
        switch provider {
        case .openAI: return Color(nsColor: .systemGreen)
        case .anthropic: return Color(nsColor: .systemOrange)
        case .groq: return Color(nsColor: .systemPink)
        case .gemini: return Color(nsColor: .systemBlue)
        }
    }

    // MARK: - Actions & Bindings

    private func apiKeyBinding(for provider: AIProvider) -> Binding<String> {
        Binding(
            get: { apiKeys[provider] ?? "" },
            set: { newValue in
                apiKeys[provider] = newValue
                keyStatus[provider] = nil
            }
        )
    }

    private func saveKey(for provider: AIProvider) {
        let key = apiKeys[provider] ?? ""
        do {
            try state.saveAPIKey(key, for: provider)
            let cleaned = key.trimmingCharacters(in: .whitespacesAndNewlines)
            apiKeys[provider] = cleaned
            keyStatus[provider] = cleaned.isEmpty ? "Removed · \(provider.endpointHost)" : "Saved · \(provider.endpointHost)"
            HapticsEngine.mediumTap()
            CuelumeEngine.shared.play(.success, options: CuelumePlayOptions(emphasis: .subtle))
            recentlySavedProvider = provider
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                if recentlySavedProvider == provider {
                    recentlySavedProvider = nil
                }
            }
        } catch {
            keyStatus[provider] = error.localizedDescription
            CuelumeEngine.shared.play(.error)
        }
    }

    private func binding(for prompt: PromptTab, keyPath: WritableKeyPath<PromptTab, String>) -> Binding<String> {
        Binding(
            get: {
                state.prompts.first(where: { $0.id == prompt.id })?[keyPath: keyPath] ?? prompt[keyPath: keyPath]
            },
            set: { newValue in
                var updated = state.prompts.first(where: { $0.id == prompt.id }) ?? prompt
                updated[keyPath: keyPath] = newValue
                state.updatePrompt(updated)
            }
        )
    }
}
