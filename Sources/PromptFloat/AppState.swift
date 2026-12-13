import AppKit
import Foundation
import ImageIO
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    private enum DefaultsKey {
        static let prompts = "promptTabs"
        static let selectedPrompt = "selectedPromptID"
        static let isDictionaryMode = "isDictionaryMode"
        static let model = "selectedModel"
        static let provider = "selectedProvider"
        static let responseLanguages = "responseLanguages"
        static let activeResponseLanguage = "activeResponseLanguage"
        static let quickNotes = "quickNotes"
        static let recentDictionaryItems = "recentDictionaryItems"
        static let soundEnabled = "cuelumeSoundEnabled"
        static let soundVolume = "cuelumeSoundVolume"
        static let soundTheme = "cuelumeSoundTheme"
    }

    @Published private(set) var prompts: [PromptTab]
    @Published var selectedPromptID: UUID
    @Published var isDictionaryMode: Bool
    @Published private(set) var dictionaryResult: DictionaryLookupResult = .empty
    @Published private(set) var dictionaryBackStack: [String] = []
    @Published private(set) var recentDictionaryItems: [RecentDictionaryItem]
    @Published var provider: AIProvider
    @Published var model: String
    @Published private(set) var soundEnabled: Bool
    @Published private(set) var soundVolume: Double
    @Published private(set) var soundTheme: CuelumeTheme
    @Published var input = "" {
        didSet {
            if isDictionaryMode {
                let isDeleting = !isNavigatingDictionary && input.count < oldValue.count
                if !isNavigatingDictionary && input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    dictionaryBackStack.removeAll()
                }
                scheduleDictionaryLookup(for: input, shouldRecordHistory: !isDeleting)
            }
        }
    }
    @Published var quickNoteDraft = ""
    @Published private(set) var quickNotes: [QuickNoteItem]
    @Published var attachments: [ImageAttachment] = []
    @Published var messages: [ChatMessage] = []
    @Published var output = ""
    @Published var isSending = false
    @Published var errorMessage: String?
    @Published private(set) var configuredProviders: Set<AIProvider>
    @Published private(set) var responseLanguages: [AIResponseLanguage]
    @Published private(set) var activeResponseLanguageID: String?

    private let defaults: UserDefaults
    private let client: AIClient
    private let dictionaryEngine: DictionaryEngine
    private let apiKeyReader: (AIProvider) -> String
    private let apiKeyWriter: (String, AIProvider) throws -> Void
    private var conversationID = UUID()
    private var activeRequestID: UUID?
    private var activeResponseTask: Task<String, Error>?
    private var dictionaryLookupTask: Task<Void, Never>?
    private var dictionaryHistoryTask: Task<Void, Never>?
    private var isNavigatingDictionary = false

    init(
        defaults: UserDefaults = .standard,
        client: AIClient = AIClient(),
        dictionaryEngine: DictionaryEngine = .shared,
        apiKeyReader: @escaping (AIProvider) -> String = { KeychainStore.readAPIKey(for: $0) },
        apiKeyWriter: @escaping (String, AIProvider) throws -> Void = { try KeychainStore.saveAPIKey($0, for: $1) }
    ) {
        self.defaults = defaults
        self.client = client
        self.dictionaryEngine = dictionaryEngine
        self.apiKeyReader = apiKeyReader
        self.apiKeyWriter = apiKeyWriter

        let loadedPrompts: [PromptTab]
        if let data = defaults.data(forKey: DefaultsKey.prompts),
           let saved = try? JSONDecoder().decode([PromptTab].self, from: data),
           !saved.isEmpty {
            let withoutPlaceholder = saved.filter { !$0.isUntouchedPlaceholder }
            loadedPrompts = withoutPlaceholder.isEmpty ? PromptTab.defaults : withoutPlaceholder
            if withoutPlaceholder.count != saved.count,
               let cleanedData = try? JSONEncoder().encode(loadedPrompts) {
                defaults.set(cleanedData, forKey: DefaultsKey.prompts)
            }
        } else {
            loadedPrompts = PromptTab.defaults
        }
        prompts = loadedPrompts

        let selectedString = defaults.string(forKey: DefaultsKey.selectedPrompt)
        let selected = selectedString.flatMap(UUID.init(uuidString:))
        selectedPromptID = loadedPrompts.contains(where: { $0.id == selected }) ? selected! : loadedPrompts[0].id
        isDictionaryMode = defaults.bool(forKey: DefaultsKey.isDictionaryMode)
        let loadedProvider = defaults.string(forKey: DefaultsKey.provider).flatMap(AIProvider.init(rawValue:)) ?? .openAI
        provider = loadedProvider
        let providerModel = defaults.string(forKey: Self.modelKey(for: loadedProvider))
            ?? (loadedProvider == .openAI ? defaults.string(forKey: DefaultsKey.model) : nil)
        model = loadedProvider.models.contains(where: { $0.id == providerModel })
            ? providerModel!
            : loadedProvider.defaultModel

        let savedLanguageIDs = Set(defaults.stringArray(forKey: DefaultsKey.responseLanguages) ?? [])
        let loadedResponseLanguages = AIResponseLanguage.allCases.filter { savedLanguageIDs.contains($0.rawValue) }
        responseLanguages = loadedResponseLanguages
        let savedActiveLanguageID = defaults.string(forKey: DefaultsKey.activeResponseLanguage)
        activeResponseLanguageID = loadedResponseLanguages.contains(where: { $0.id == savedActiveLanguageID })
            ? savedActiveLanguageID
            : loadedResponseLanguages.first?.id

        if let notesData = defaults.data(forKey: DefaultsKey.quickNotes),
           let savedNotes = try? JSONDecoder().decode([QuickNoteItem].self, from: notesData) {
            quickNotes = savedNotes
        } else {
            quickNotes = []
        }

        if let recentData = defaults.data(forKey: DefaultsKey.recentDictionaryItems),
           let savedRecent = try? JSONDecoder().decode([RecentDictionaryItem].self, from: recentData) {
            recentDictionaryItems = savedRecent
        } else {
            recentDictionaryItems = []
        }

        configuredProviders = Set(
            AIProvider.allCases.filter { !apiKeyReader($0).isEmpty }
        )

        let loadedSoundEnabled = defaults.object(forKey: DefaultsKey.soundEnabled) as? Bool ?? true
        let loadedSoundVolume = (defaults.object(forKey: DefaultsKey.soundVolume) as? Double).map { min(1.0, max(0.0, $0)) } ?? 0.78
        let loadedSoundTheme = defaults.string(forKey: DefaultsKey.soundTheme).flatMap(CuelumeTheme.init(rawValue:)) ?? .default
        soundEnabled = loadedSoundEnabled
        soundVolume = loadedSoundVolume
        soundTheme = loadedSoundTheme
        CuelumeEngine.shared.setEnabled(loadedSoundEnabled)
        CuelumeEngine.shared.setVolume(loadedSoundVolume)
        CuelumeEngine.shared.setTheme(loadedSoundTheme)
    }

    var selectedPrompt: PromptTab {
        prompts.first(where: { $0.id == selectedPromptID }) ?? prompts[0]
    }

    var canSend: Bool {
        !isDictionaryMode && !isSending && (!input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    var canAddQuickNote: Bool {
        !quickNoteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasAPIKey: Bool {
        configuredProviders.contains(provider)
    }

    var activeResponseLanguage: AIResponseLanguage? {
        guard let activeResponseLanguageID else { return nil }
        return responseLanguages.first { $0.id == activeResponseLanguageID }
    }

    func setSoundEnabled(_ enabled: Bool) {
        soundEnabled = enabled
        defaults.set(enabled, forKey: DefaultsKey.soundEnabled)
        CuelumeEngine.shared.setEnabled(enabled)
        if enabled {
            _ = CuelumeEngine.shared.unlock()
            CuelumeEngine.shared.play(.toggle, options: CuelumePlayOptions(emphasis: .subtle, direction: .forward))
        }
    }

    func setSoundVolume(_ volume: Double) {
        let clamped = min(1.0, max(0.0, volume))
        soundVolume = clamped
        defaults.set(clamped, forKey: DefaultsKey.soundVolume)
        CuelumeEngine.shared.setVolume(clamped)
    }

    func setSoundTheme(_ theme: CuelumeTheme, preview: Bool = true) {
        soundTheme = theme
        defaults.set(theme.rawValue, forKey: DefaultsKey.soundTheme)
        CuelumeEngine.shared.setTheme(theme)
        if preview && soundEnabled {
            _ = CuelumeEngine.shared.unlock()
            CuelumeEngine.shared.play(.tap)
        }
    }

    func selectPrompt(_ id: UUID) {
        guard let targetIdx = prompts.firstIndex(where: { $0.id == id }) else { return }
        let wasDict = isDictionaryMode
        let prevIdx = prompts.firstIndex(where: { $0.id == selectedPromptID }) ?? 0
        if isDictionaryMode {
            commitCurrentDictionaryEntryToHistory()
            isDictionaryMode = false
            defaults.set(false, forKey: DefaultsKey.isDictionaryMode)
        }
        let changed = wasDict || selectedPromptID != id
        selectedPromptID = id
        defaults.set(id.uuidString, forKey: DefaultsKey.selectedPrompt)
        if changed {
            let dir: CuelumeDirection? = wasDict ? .back : (targetIdx > prevIdx ? .forward : (targetIdx < prevIdx ? .back : nil))
            CuelumeEngine.shared.play(.select, options: CuelumePlayOptions(direction: dir))
        }
    }

    func selectDictionaryMode() {
        let wasDictionary = isDictionaryMode
        if !isDictionaryMode {
            isDictionaryMode = true
            defaults.set(true, forKey: DefaultsKey.isDictionaryMode)
            CuelumeEngine.shared.play(.select, options: CuelumePlayOptions(direction: .forward))
        }
        if !wasDictionary || !input.isEmpty {
            scheduleDictionaryLookup(for: input, shouldRecordHistory: true)
        }
    }

    func lookupDictionaryWord(_ word: String, pushToBackStack: Bool = true) {
        if !isDictionaryMode {
            isDictionaryMode = true
            defaults.set(true, forKey: DefaultsKey.isDictionaryMode)
        }
        commitCurrentDictionaryEntryToHistory()
        let currentTrimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if pushToBackStack,
           !currentTrimmed.isEmpty,
           currentTrimmed.caseInsensitiveCompare(word) != .orderedSame {
            if dictionaryBackStack.last?.caseInsensitiveCompare(currentTrimmed) != .orderedSame {
                dictionaryBackStack.append(currentTrimmed)
            }
        } else if !pushToBackStack {
            dictionaryBackStack.removeAll()
        }
        CuelumeEngine.shared.play(.navigate, options: CuelumePlayOptions(emphasis: .subtle, direction: .forward))
        isNavigatingDictionary = true
        input = word
        isNavigatingDictionary = false
    }

    func navigateDictionaryBack() {
        guard let previous = dictionaryBackStack.popLast() else { return }
        commitCurrentDictionaryEntryToHistory()
        CuelumeEngine.shared.play(.navigate, options: CuelumePlayOptions(emphasis: .subtle, direction: .back))
        isNavigatingDictionary = true
        input = previous
        isNavigatingDictionary = false
    }

    func removeRecentDictionaryItem(_ id: String) {
        recentDictionaryItems.removeAll { $0.id == id }
        persistRecentDictionaryItems()
    }

    func clearRecentDictionaryItems() {
        recentDictionaryItems.removeAll()
        persistRecentDictionaryItems()
    }

    func commitCurrentDictionaryEntryToHistory() {
        guard let entry = dictionaryResult.primary else { return }
        recordRecentDictionaryEntry(entry, query: dictionaryResult.query, allowPrefixMerge: false)
    }

    private func recordRecentDictionaryEntry(_ entry: DictionaryEntry, query: String, allowPrefixMerge: Bool) {
        let qTrim = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard qTrim.count >= 2, entry.word.count >= 2 else { return }
        let preview = entry.meanings.first ?? entry.englishDefinitions.first?.text ?? ""
        let now = Date()
        let newItem = RecentDictionaryItem(
            word: entry.word,
            preview: preview,
            direction: entry.direction,
            updatedAt: now
        )

        if allowPrefixMerge,
           let top = recentDictionaryItems.first,
           top.direction == newItem.direction,
           now.timeIntervalSince(top.updatedAt) < 6.0 {
            let a = top.word.lowercased()
            let b = newItem.word.lowercased()
            if b.hasPrefix(a) || a.hasPrefix(b) {
                recentDictionaryItems.removeFirst()
            }
        }

        recentDictionaryItems.removeAll { $0.id == newItem.id }
        recentDictionaryItems.insert(newItem, at: 0)
        if recentDictionaryItems.count > 30 {
            recentDictionaryItems = Array(recentDictionaryItems.prefix(30))
        }
        persistRecentDictionaryItems()
    }

    private func persistRecentDictionaryItems() {
        if let data = try? JSONEncoder().encode(recentDictionaryItems) {
            defaults.set(data, forKey: DefaultsKey.recentDictionaryItems)
        }
    }

    private func scheduleDictionaryLookup(for rawText: String, shouldRecordHistory: Bool = true) {
        dictionaryLookupTask?.cancel()
        dictionaryHistoryTask?.cancel()
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            dictionaryResult = .empty
            return
        }
        let immediateCommit = isNavigatingDictionary
        let engine = dictionaryEngine
        dictionaryLookupTask = Task { [weak self] in
            let result = await engine.lookup(trimmed)
            guard !Task.isCancelled, let self else { return }
            self.dictionaryResult = result
            guard shouldRecordHistory, let primary = result.primary else { return }
            if immediateCommit {
                self.recordRecentDictionaryEntry(primary, query: trimmed, allowPrefixMerge: false)
            } else {
                self.dictionaryHistoryTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 850_000_000)
                    guard !Task.isCancelled, let self else { return }
                    self.recordRecentDictionaryEntry(primary, query: trimmed, allowPrefixMerge: true)
                }
            }
        }
    }

    func setModel(_ value: String) {
        guard provider.models.contains(where: { $0.id == value }) else { return }
        model = value
        defaults.set(value, forKey: Self.modelKey(for: provider))
    }

    func setProvider(_ value: AIProvider) {
        provider = value
        defaults.set(value.rawValue, forKey: DefaultsKey.provider)
        let savedModel = defaults.string(forKey: Self.modelKey(for: value))
        model = value.models.contains(where: { $0.id == savedModel }) ? savedModel! : value.defaultModel
    }

    func saveResponseLanguages(_ selected: Set<AIResponseLanguage>) {
        let ordered = AIResponseLanguage.allCases.filter { selected.contains($0) }
        responseLanguages = ordered
        defaults.set(ordered.map(\.rawValue), forKey: DefaultsKey.responseLanguages)

        if let active = activeResponseLanguageID,
           ordered.contains(where: { $0.id == active }) {
            return
        }

        activeResponseLanguageID = ordered.first?.id
        if let activeResponseLanguageID {
            defaults.set(activeResponseLanguageID, forKey: DefaultsKey.activeResponseLanguage)
        } else {
            defaults.removeObject(forKey: DefaultsKey.activeResponseLanguage)
        }
    }

    func selectResponseLanguage(_ language: AIResponseLanguage) {
        guard responseLanguages.contains(language) else { return }
        let prevIdx = responseLanguages.firstIndex(where: { $0.id == activeResponseLanguageID })
        let nextIdx = responseLanguages.firstIndex(of: language)
        let changed = activeResponseLanguageID != language.id
        activeResponseLanguageID = language.id
        defaults.set(language.id, forKey: DefaultsKey.activeResponseLanguage)
        if changed {
            let dir: CuelumeDirection?
            if let prevIdx, let nextIdx, prevIdx != nextIdx {
                dir = nextIdx > prevIdx ? .forward : .back
            } else {
                dir = nil
            }
            CuelumeEngine.shared.play(.select, options: CuelumePlayOptions(emphasis: .subtle, direction: dir))
        }
    }

    @discardableResult
    func stepResponseLanguage(by delta: Int) -> Bool {
        guard responseLanguages.count > 1, delta != 0 else { return false }
        let currentIndex = responseLanguages.firstIndex(where: { $0.id == activeResponseLanguageID }) ?? 0
        let nextIndex = max(0, min(responseLanguages.count - 1, currentIndex + delta))
        guard nextIndex != currentIndex else { return false }
        selectResponseLanguage(responseLanguages[nextIndex])
        return true
    }

    func saveAPIKey(_ value: String, for provider: AIProvider) throws {
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        try apiKeyWriter(cleaned, provider)
        if cleaned.isEmpty {
            configuredProviders.remove(provider)
        } else {
            configuredProviders.insert(provider)
        }
    }

    func currentAPIKey(for provider: AIProvider? = nil) -> String {
        apiKeyReader(provider ?? self.provider)
    }

    @discardableResult
    func addPrompt() -> PromptTab {
        let tab = PromptTab(
            name: PromptTab.placeholderName,
            symbol: PromptTab.placeholderSymbol,
            prompt: PromptTab.placeholderInstructions
        )
        prompts.append(tab)
        selectedPromptID = tab.id
        defaults.set(tab.id.uuidString, forKey: DefaultsKey.selectedPrompt)
        persistPrompts()
        return tab
    }

    func updatePrompt(_ updated: PromptTab) {
        guard let index = prompts.firstIndex(where: { $0.id == updated.id }) else { return }
        prompts[index] = updated
        persistPrompts()
    }

    @discardableResult
    func movePrompt(id: UUID, toIndex targetIndex: Int) -> Bool {
        guard prompts.count > 1,
              let fromIndex = prompts.firstIndex(where: { $0.id == id }) else {
            return false
        }
        let clampedTarget = max(0, min(prompts.count - 1, targetIndex))
        guard fromIndex != clampedTarget else { return false }
        let moved = prompts.remove(at: fromIndex)
        prompts.insert(moved, at: clampedTarget)
        persistPrompts()
        return true
    }

    func deletePrompt(_ id: UUID) {
        guard prompts.count > 1 else { return }
        prompts.removeAll { $0.id == id }
        if selectedPromptID == id {
            selectedPromptID = prompts[0].id
            defaults.set(selectedPromptID.uuidString, forKey: DefaultsKey.selectedPrompt)
        }
        persistPrompts()
    }

    func resetPrompts() {
        prompts = PromptTab.defaults
        selectedPromptID = prompts[0].id
        defaults.set(selectedPromptID.uuidString, forKey: DefaultsKey.selectedPrompt)
        persistPrompts()
    }

    @discardableResult
    func addQuickNote(_ text: String? = nil) -> QuickNoteItem? {
        let raw = text ?? quickNoteDraft
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let note = QuickNoteItem(text: trimmed)
        quickNotes.insert(note, at: 0)
        if text == nil {
            quickNoteDraft = ""
        }
        persistQuickNotes()
        CuelumeEngine.shared.play(.success, options: CuelumePlayOptions(emphasis: .subtle))
        return note
    }

    func deleteQuickNote(_ id: UUID) {
        quickNotes.removeAll { $0.id == id }
        persistQuickNotes()
    }

    func clearQuickNotes() {
        quickNotes = []
        persistQuickNotes()
    }

    func addImage(data: Data, filename: String = "Pasted image.png") {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2_048,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else {
            errorMessage = "That clipboard item is not a supported image."
            CuelumeEngine.shared.play(.warning, options: CuelumePlayOptions(emphasis: .subtle))
            return
        }
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            errorMessage = "That clipboard item could not be prepared."
            CuelumeEngine.shared.play(.warning, options: CuelumePlayOptions(emphasis: .subtle))
            return
        }
        attachments.append(ImageAttachment(data: png, filename: filename))
        CuelumeEngine.shared.play(.open, options: CuelumePlayOptions(emphasis: .subtle))
    }

    func removeAttachment(_ id: UUID) {
        attachments.removeAll { $0.id == id }
    }

    func clearConversation() {
        if isDictionaryMode {
            commitCurrentDictionaryEntryToHistory()
        }
        activeResponseTask?.cancel()
        activeResponseTask = nil
        dictionaryLookupTask?.cancel()
        dictionaryLookupTask = nil
        dictionaryHistoryTask?.cancel()
        dictionaryHistoryTask = nil
        dictionaryBackStack.removeAll()
        conversationID = UUID()
        activeRequestID = nil
        isSending = false
        input = ""
        dictionaryResult = .empty
        attachments = []
        messages = []
        output = ""
        errorMessage = nil
    }

    func send() async {
        guard canSend else { return }
        await performSend(
            text: input,
            images: attachments,
            prompt: selectedPrompt,
            clearComposer: true
        )
    }

    func send(_ message: ChatMessage, toPromptID promptID: UUID) async {
        guard !isSending,
              let targetPrompt = prompts.first(where: { $0.id == promptID }),
              !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !message.attachments.isEmpty else { return }

        selectPrompt(targetPrompt.id)
        await performSend(
            text: message.text,
            images: message.attachments,
            prompt: targetPrompt,
            clearComposer: false
        )
    }

    private func performSend(
        text sentText: String,
        images sentImages: [ImageAttachment],
        prompt sentPrompt: PromptTab,
        clearComposer: Bool
    ) async {
        let sentProvider = provider
        let sentModel = model
        let sentResponseLanguage = activeResponseLanguage
        let sentInstructions = finalAnswerInstructions(for: sentPrompt, responseLanguage: sentResponseLanguage)
        let sentConversationID = conversationID

        // Move the complete draft into the conversation before validation or
        // networking so the composer clears immediately when the user sends.
        messages.append(ChatMessage(
            role: .user,
            text: sentText,
            attachments: sentImages,
            promptID: sentPrompt.id,
            promptName: sentPrompt.name
        ))
        if clearComposer {
            input = ""
            attachments = []
        }
        output = ""
        errorMessage = nil

        let key = currentAPIKey(for: sentProvider)
        guard !key.isEmpty else {
            errorMessage = "Add your \(sentProvider.companyName) API key in Settings before sending."
            CuelumeEngine.shared.play(.warning, options: CuelumePlayOptions(emphasis: .subtle))
            return
        }
        guard sentImages.isEmpty || sentProvider.supportsImages(model: sentModel) else {
            errorMessage = "\(sentModel) does not accept images on Groq. Choose Qwen 3.6 27B or start a new message without the attachment."
            CuelumeEngine.shared.play(.warning, options: CuelumePlayOptions(emphasis: .subtle))
            return
        }

        let requestID = UUID()
        activeRequestID = requestID
        isSending = true
        CuelumeEngine.shared.play(.loading)
        defer {
            if activeRequestID == requestID {
                activeRequestID = nil
                activeResponseTask = nil
                isSending = false
            }
        }

        do {
            let responseTask = Task {
                try await client.respond(
                    provider: sentProvider,
                    apiKey: key,
                    model: sentModel,
                    instructions: sentInstructions,
                    text: sentText,
                    images: sentImages
                )
            }
            activeResponseTask = responseTask
            let result = try await responseTask.value
            guard sentConversationID == conversationID else { return }
            output = result
            messages.append(ChatMessage(
                role: .assistant,
                text: result,
                promptID: sentPrompt.id,
                promptName: sentPrompt.name,
                provider: sentProvider
            ))
            CuelumeEngine.shared.play(.ready)
        } catch {
            guard sentConversationID == conversationID else { return }
            errorMessage = error.localizedDescription
            CuelumeEngine.shared.play(.error)
        }
    }

    private func persistPrompts() {
        if let data = try? JSONEncoder().encode(prompts) {
            defaults.set(data, forKey: DefaultsKey.prompts)
        }
    }

    private func persistQuickNotes() {
        if let data = try? JSONEncoder().encode(quickNotes) {
            defaults.set(data, forKey: DefaultsKey.quickNotes)
        }
    }

    func finalAnswerInstructions(
        for prompt: PromptTab,
        responseLanguage: AIResponseLanguage?
    ) -> String {
        var instructions = """
        \(prompt.prompt)

        Output contract:
        - Return only the final user-facing result.
        - Never reveal or narrate analysis, reasoning, scratch work, hidden thinking, or a thinking process.
        - Never emit <think>, <analysis>, or similar internal tags.
        - Do not restate the request or explain your approach unless the user explicitly asks for an explanation.
        - For translation and rewriting tasks, return only the translated or rewritten text.
        - You may use Markdown when formatting materially improves the final result.
        """

        if let responseLanguage {
            instructions += """


            Response language requirement:
            - \(responseLanguage.outputInstruction)
            - This language selection overrides the language detected from the user's input.
            """
        }
        return instructions
    }

    private static func modelKey(for provider: AIProvider) -> String {
        "\(DefaultsKey.model).\(provider.rawValue)"
    }
}
