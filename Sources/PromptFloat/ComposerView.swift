import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Notification.Name {
    static let promptFloatPastedImage = Notification.Name("PromptFloatPastedImage")
    static let promptFloatFocusInput = Notification.Name("PromptFloatFocusInput")
}

struct ComposerView: View {
    @ObservedObject var state: AppState
    let openSettings: () -> Void
    var resetWindowFrame: () -> Void = {}
    let closePanel: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tabCapsuleNamespace
    @Namespace private var langCapsuleNamespace

    @State private var editingPromptID: UUID?
    @State private var routingMessageID: UUID?
    @State private var hoveredMessageID: UUID?
    @State private var hoveredTabID: UUID?
    @State private var hoveredDictionaryTab = false
    @State private var tabsHovered = false
    @State private var headerHovered = false
    @State private var showAttachmentOptions = false
    @State private var inputHeight: CGFloat = 20

    // Direct manipulation horizontal tab reorder state
    @State private var draggingTabID: UUID?
    @State private var draggingTabOffsetX: CGFloat = 0
    @State private var dragCompensationX: CGFloat = 0
    @State private var tabWidths: [UUID: CGFloat] = [:]

    // Choreographed attachment & send micro-interaction state
    @State private var deletingAttachmentIDs: Set<UUID> = []
    @State private var hoveredAttachmentID: UUID?
    @State private var sendPopScale: CGFloat = 1.0

    private let bottomID = "conversation-bottom"

    private var areTabsExpanded: Bool {
        state.isDictionaryMode || state.messages.isEmpty || tabsHovered || hoveredTabID != nil || hoveredDictionaryTab || editingPromptID != nil || draggingTabID != nil
    }

    private var visiblePrompts: [PromptTab] {
        areTabsExpanded ? state.prompts : (state.isDictionaryMode ? [] : [state.selectedPrompt])
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            conversation
                .clipped()
            composer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(.white.opacity(0.08), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for: .promptFloatPastedImage)) { note in
            guard let data = note.object as? Data else { return }
            state.addImage(data: data)
        }
        .onExitCommand(perform: handleClosePanel)
    }

    private var header: some View {
        HStack(spacing: 0) {
            if state.isDictionaryMode, let previousWord = state.dictionaryBackStack.last {
                dictionaryBackButton(previousWord: previousWord)
                    .padding(.leading, 14)
                    .transition(
                        .scale(scale: 0.9, anchor: .leading)
                            .combined(with: .opacity)
                    )
            }

            WindowDragRegion(onDoubleClick: resetWindowFrame)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            compactIconButton("xmark", help: "Close (Esc)", action: handleClosePanel)
                .opacity(headerHovered ? 0.92 : 0.36)
                .padding(.trailing, 14)
        }
        .frame(height: 32)
        .animation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion), value: state.dictionaryBackStack.count)
        .animation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion), value: headerHovered)
        .onHover { headerHovered = $0 }
    }

    private func handleClosePanel() {
        if state.isDictionaryMode {
            state.commitCurrentDictionaryEntryToHistory()
        }
        closePanel()
    }

    private func dictionaryBackButton(previousWord: String) -> some View {
        let goBack = {
            HapticsEngine.lightTap()
            state.navigateDictionaryBack()
            NotificationCenter.default.post(name: .promptFloatFocusInput, object: nil)
        }
        return Button(action: goBack) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .semibold))
                Text(previousWord)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: 23)
            .background(Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: 12))
        .overlay {
            TabClickHandler(onLeftClick: goBack)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: 165, alignment: .leading)
        .help("Back to “\(previousWord)”")
    }

    private func compactIconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .regular))
                .frame(width: 25, height: 25)
                .contentShape(Circle())
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: 8))
        .overlay {
            TabClickHandler(onLeftClick: action)
        }
        .foregroundStyle(.secondary)
        .help(help)
    }

    private var promptTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(visiblePrompts) { prompt in
                    promptTabPill(prompt)
                        .transition(
                            .asymmetric(
                                insertion: .opacity
                                    .combined(with: .scale(scale: 0.88, anchor: .leading))
                                    .combined(with: .offset(x: -8)),
                                removal: .opacity
                                    .combined(with: .scale(scale: 0.88, anchor: .leading))
                                    .combined(with: .offset(x: -8))
                            )
                        )
                }

                if areTabsExpanded || state.isDictionaryMode {
                    dictionaryTabPill
                        .transition(
                            .asymmetric(
                                insertion: .opacity
                                    .combined(with: .scale(scale: 0.88, anchor: .leading))
                                    .combined(with: .offset(x: -8)),
                                removal: .opacity
                                    .combined(with: .scale(scale: 0.88, anchor: .leading))
                                    .combined(with: .offset(x: -8))
                            )
                        )
                }
            }
            .padding(.vertical, 2)
            .padding(.trailing, 8)
            .contentShape(Rectangle())
            .onHover { hovering in
                updateTabsHover(hovering)
            }
        }
        .frame(height: 30)
        .animation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion), value: areTabsExpanded)
        .animation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion), value: state.selectedPromptID)
        .animation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion), value: state.isDictionaryMode)
    }

    private func updateTabsHover(_ hovering: Bool) {
        if hovering {
            tabsHovered = true
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                if hoveredTabID == nil && !hoveredDictionaryTab && draggingTabID == nil {
                    tabsHovered = false
                }
            }
        }
    }

    private var dictionaryTabPill: some View {
        let isSelected = state.isDictionaryMode
        let isHovered = hoveredDictionaryTab
        let isSiblingReceded = draggingTabID != nil

        return HStack(spacing: 4) {
            Image(systemName: "character.book.closed")
                .font(.system(size: 10, weight: .regular))
            Text("Dictionary")
                .font(.system(size: 11, weight: isSelected ? .medium : .regular))
        }
        .foregroundStyle(isSelected ? .primary : .secondary)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 9)
        .frame(height: 26)
        .background {
            if isSelected {
                Capsule()
                    .fill(Color.white.opacity(isHovered ? 0.19 : 0.145))
                    .overlay {
                        Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75)
                    }
                    .matchedGeometryEffect(id: "activeTabCapsule", in: tabCapsuleNamespace)
            } else if isHovered {
                Capsule().fill(Color.white.opacity(0.085))
            }
        }
        .scaleEffect(isSiblingReceded && !reduceMotion ? 0.992 : 1.0)
        .opacity(isSiblingReceded ? 0.76 : 1.0)
        .animation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion), value: isHovered)
        .overlay {
            TabClickHandler(
                onLeftClick: {
                    if !state.isDictionaryMode {
                        HapticsEngine.lightTap()
                    }
                    state.selectDictionaryMode()
                },
                onHover: { hovering in
                    hoveredDictionaryTab = hovering
                    if hovering {
                        tabsHovered = true
                    } else {
                        updateTabsHover(false)
                    }
                }
            )
        }
        .help("Offline EN ↔ FA Dictionary (live & typo-tolerant, no AI tokens used)")
    }

    private func promptTabPill(_ prompt: PromptTab) -> some View {
        let isSelected = !state.isDictionaryMode && prompt.id == state.selectedPromptID
        let isHovered = hoveredTabID == prompt.id
        let isDraggingThis = draggingTabID == prompt.id
        let isSiblingDragging = draggingTabID != nil && !isDraggingThis
        let canReorder = areTabsExpanded && state.prompts.count > 1

        return Text(prompt.name)
            .font(.system(size: 11, weight: isSelected ? .medium : .regular))
            .foregroundStyle(isSelected || isDraggingThis ? .primary : .secondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background {
                if isDraggingThis {
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay {
                            Capsule().fill(Color.white.opacity(0.18))
                        }
                        .overlay {
                            Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
                        }
                } else if isSelected {
                    Capsule()
                        .fill(Color.white.opacity(isHovered ? 0.19 : 0.145))
                        .overlay {
                            Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75)
                        }
                        .matchedGeometryEffect(id: "activeTabCapsule", in: tabCapsuleNamespace)
                } else if isHovered {
                    Capsule().fill(Color.white.opacity(0.085))
                }
            }
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { tabWidths[prompt.id] = geo.size.width }
                        .onChange(of: geo.size.width) { _, newW in tabWidths[prompt.id] = newW }
                }
            }
            .scaleEffect(
                reduceMotion
                    ? 1.0
                    : (isDraggingThis ? 1.025 : (isSiblingDragging ? 0.992 : 1.0))
            )
            .opacity(isSiblingDragging ? 0.78 : 1.0)
            .shadow(
                color: .black.opacity(isDraggingThis ? 0.36 : 0),
                radius: isDraggingThis ? 9 : 0,
                x: 0,
                y: isDraggingThis ? 3 : 0
            )
            // Axis-locked horizontal translation: y is strictly locked to 0
            .offset(x: isDraggingThis ? draggingTabOffsetX : 0, y: 0)
            .zIndex(isDraggingThis ? 20 : 0)
            .animation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion), value: isHovered)
            .animation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion), value: isDraggingThis)
            .overlay {
                TabClickHandler(
                    onLeftClick: {
                        if state.isDictionaryMode || state.selectedPromptID != prompt.id {
                            HapticsEngine.lightTap()
                        }
                        state.selectPrompt(prompt.id)
                    },
                    onRightClick: {
                        state.selectPrompt(prompt.id)
                        editingPromptID = prompt.id
                    },
                    onHover: { hovering in
                        if hovering {
                            hoveredTabID = prompt.id
                            tabsHovered = true
                        } else {
                            if hoveredTabID == prompt.id {
                                hoveredTabID = nil
                            }
                            updateTabsHover(false)
                        }
                    },
                    onDragBegan: canReorder ? {
                        draggingTabID = prompt.id
                        draggingTabOffsetX = 0
                        dragCompensationX = 0
                        HapticsEngine.mediumTap()
                    } : nil,
                    onHorizontalDrag: canReorder ? { rawDeltaX in
                        handleHorizontalTabDrag(promptID: prompt.id, rawDeltaX: rawDeltaX)
                    } : nil,
                    onDragEnded: canReorder ? {
                        HapticsEngine.lightTap()
                        withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                            draggingTabID = nil
                            draggingTabOffsetX = 0
                            dragCompensationX = 0
                        }
                    } : nil
                )
            }
            .help("\(prompt.name) · Drag to reorder · Right-click to edit")
            .popover(isPresented: editorBinding(for: prompt.id), arrowEdge: .bottom) {
                if let current = state.prompts.first(where: { $0.id == prompt.id }) {
                    PromptQuickEditor(
                        prompt: current,
                        onCancel: { editingPromptID = nil },
                        onSave: { updated in
                            state.updatePrompt(updated)
                            editingPromptID = nil
                        }
                    )
                    .id(current.id)
                }
            }
    }

    private func handleHorizontalTabDrag(promptID: UUID, rawDeltaX: CGFloat) {
        guard draggingTabID == promptID,
              let currentIndex = state.prompts.firstIndex(where: { $0.id == promptID }) else { return }

        var effectiveOffset = rawDeltaX - dragCompensationX
        let spacing: CGFloat = 4

        if effectiveOffset > 0, currentIndex + 1 < state.prompts.count {
            let nextPrompt = state.prompts[currentIndex + 1]
            let stride = (tabWidths[nextPrompt.id] ?? 62) + spacing
            if effectiveOffset > stride * 0.54 {
                withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                    _ = state.movePrompt(id: promptID, toIndex: currentIndex + 1)
                }
                dragCompensationX += stride
                effectiveOffset -= stride
                HapticsEngine.selection()
                CuelumeEngine.shared.play(.select, options: CuelumePlayOptions(emphasis: .subtle, direction: .forward))
            }
        } else if effectiveOffset < 0, currentIndex - 1 >= 0 {
            let prevPrompt = state.prompts[currentIndex - 1]
            let stride = (tabWidths[prevPrompt.id] ?? 62) + spacing
            if effectiveOffset < -stride * 0.54 {
                withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                    _ = state.movePrompt(id: promptID, toIndex: currentIndex - 1)
                }
                dragCompensationX -= stride
                effectiveOffset += stride
                HapticsEngine.selection()
                CuelumeEngine.shared.play(.select, options: CuelumePlayOptions(emphasis: .subtle, direction: .back))
            }
        }

        draggingTabOffsetX = effectiveOffset
    }

    private func editorBinding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { editingPromptID == id },
            set: { isPresented in
                if !isPresented, editingPromptID == id {
                    editingPromptID = nil
                }
            }
        )
    }

    @ViewBuilder
    private var conversation: some View {
        if state.isDictionaryMode {
            DictionaryResultsView(
                result: state.dictionaryResult,
                recentItems: state.recentDictionaryItems,
                onSelectWord: { word in
                    state.lookupDictionaryWord(word, pushToBackStack: true)
                    NotificationCenter.default.post(name: .promptFloatFocusInput, object: nil)
                },
                onSelectRecentWord: { word in
                    state.lookupDictionaryWord(word, pushToBackStack: false)
                    NotificationCenter.default.post(name: .promptFloatFocusInput, object: nil)
                },
                onRemoveRecentItem: { id in
                    state.removeRecentDictionaryItem(id)
                },
                onClearRecentItems: {
                    state.clearRecentDictionaryItems()
                },
                onDoubleClickHeader: resetWindowFrame
            )
            .onAppear {
                if !state.input.isEmpty {
                    state.selectDictionaryMode()
                }
            }
        } else if state.messages.isEmpty && !state.isSending && state.errorMessage == nil {
            WindowDragRegion(onDoubleClick: resetWindowFrame)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(state.messages) { message in
                            messageView(message)
                        }

                        if state.isSending {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.mini)
                                Text("\(state.provider.title) is responding…")
                                    .font(.system(size: 10, weight: .regular))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 3)
                        }

                        if let error = state.errorMessage {
                            errorView(error)
                        }

                        Color.clear.frame(height: 1).id(bottomID)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                }
                .onAppear { scrollToBottom(proxy, animated: false) }
                .onChange(of: state.messages.count) { _, _ in scrollToBottom(proxy) }
                .onChange(of: state.isSending) { _, _ in scrollToBottom(proxy) }
                .onChange(of: state.errorMessage) { _, _ in scrollToBottom(proxy) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func messageView(_ message: ChatMessage) -> some View {
        switch message.role {
        case .user:
            userMessage(message)
        case .assistant:
            assistantMessage(message)
        }
    }

    private func userMessage(_ message: ChatMessage) -> some View {
        let direction = TextFlow.direction(for: message.text)
        let showHeader = hoveredMessageID == message.id || routingMessageID == message.id

        return VStack(alignment: .trailing, spacing: 3) {
            HStack(spacing: 5) {
                Text("You")
                Spacer()
                messageActions(message)
                    .frame(maxWidth: showHeader ? 136 : 0, alignment: .trailing)
                    .opacity(showHeader ? 1 : 0)
                    .clipped()
            }
            .font(.system(size: 9, weight: .regular))
            .foregroundStyle(.secondary)
            .frame(maxWidth: 510)
            .environment(\.layoutDirection, .leftToRight)
            .opacity(showHeader ? 1 : 0)
            .offset(y: showHeader || reduceMotion ? 0 : 2)
            .allowsHitTesting(showHeader)

            VStack(alignment: .leading, spacing: 7) {
                if !message.attachments.isEmpty {
                    historyAttachments(message.attachments)
                }
                if !message.text.isEmpty {
                    RichTextView(markdown: message.text)
                        .environment(\.layoutDirection, direction)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: 510, alignment: .leading)
            .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion)) {
                if hovering {
                    hoveredMessageID = message.id
                } else if hoveredMessageID == message.id {
                    hoveredMessageID = nil
                }
            }
        }
    }

    private func assistantMessage(_ message: ChatMessage) -> some View {
        let direction = TextFlow.direction(for: message.text)
        let showHeader = hoveredMessageID == message.id || routingMessageID == message.id

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Text(message.promptName ?? "Response")
                if let provider = message.provider {
                    Text("·")
                    Text(provider.title)
                }
                Spacer()
                messageActions(message)
                    .frame(maxWidth: showHeader ? 136 : 0, alignment: .trailing)
                    .opacity(showHeader ? 1 : 0)
                    .clipped()
            }
            .font(.system(size: 9, weight: .regular))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .environment(\.layoutDirection, .leftToRight)
            .opacity(showHeader ? 1 : 0)
            .offset(y: showHeader || reduceMotion ? 0 : 2)
            .allowsHitTesting(showHeader)

            RichTextView(markdown: message.text)
                .environment(\.layoutDirection, direction)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion)) {
                if hovering {
                    hoveredMessageID = message.id
                } else if hoveredMessageID == message.id {
                    hoveredMessageID = nil
                }
            }
        }
    }

    private func messageActions(_ message: ChatMessage) -> some View {
        return HStack(spacing: 2) {
            ChoreographedCopyButton(
                title: "Copy",
                idleSymbol: "doc.on.doc",
                cornerRadius: 6,
                height: 23
            ) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(message.text, forType: .string)
            }
            .disabled(message.text.isEmpty)
            .help("Copy message")

            Button {
                routingMessageID = message.id
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "arrowshape.turn.up.right")
                        .font(.system(size: 9, weight: .regular))
                    Text("Send")
                        .font(.system(size: 9.5, weight: .regular))
                }
                .padding(.horizontal, 6.5)
                .frame(height: 23)
            }
            .buttonStyle(HoverButtonStyle(cornerRadius: 6))
            .disabled(state.isSending || routeTargets(for: message).isEmpty)
            .help("Send to another prompt")
            .popover(isPresented: routingBinding(for: message.id), arrowEdge: .bottom) {
                routePicker(for: message)
            }
        }
        .fixedSize()
        .environment(\.layoutDirection, .leftToRight)
    }

    private func routeTargets(for message: ChatMessage) -> [PromptTab] {
        let sourcePromptID = message.promptID ?? state.selectedPromptID
        return state.prompts.filter { $0.id != sourcePromptID }
    }

    private func routingBinding(for messageID: UUID) -> Binding<Bool> {
        Binding(
            get: { routingMessageID == messageID },
            set: { isPresented in
                if !isPresented, routingMessageID == messageID {
                    routingMessageID = nil
                }
            }
        )
    }

    private func routePicker(for message: ChatMessage) -> some View {
        let targets = routeTargets(for: message)
        let wheelOptions = targets.map { prompt in
            WheelPickerOption(
                id: prompt.id,
                title: prompt.name
            )
        }
        let defaultID = targets.first?.id ?? state.selectedPromptID

        return CenterLockedWheelPicker(
            header: "Send to prompt",
            options: wheelOptions,
            initialID: defaultID,
            origin: .topTrailing,
            width: 215,
            rowHeight: 30
        ) { chosenID in
            routingMessageID = nil
            Task { await state.send(message, toPromptID: chosenID) }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func historyAttachments(_ attachments: [ImageAttachment]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(attachments) { attachment in
                    VStack(alignment: .leading, spacing: 4) {
                        if let image = AttachmentPreviewCache.image(for: attachment) {
                            Image(nsImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 84, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        Text(attachment.filename)
                            .font(.system(size: 8, weight: .regular))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(width: 84, alignment: .leading)
                    }
                }
            }
        }
    }

    private func errorView(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Couldn’t complete the request", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.orange)
            Text(error)
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if !state.hasAPIKey {
                Button("Open Settings", action: openSettings)
                    .buttonStyle(HoverButtonStyle(cornerRadius: 6))
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                    .controlSize(.mini)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 0) {
            promptTabs
                .padding(.horizontal, 2)
                .padding(.bottom, 8)

            if !state.attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(state.attachments) { attachment in
                            DisintegratingRowContainer(
                                isDeleting: deletingAttachmentIDs.contains(attachment.id),
                                onFinishDelete: {
                                    deletingAttachmentIDs.remove(attachment.id)
                                    state.removeAttachment(attachment.id)
                                }
                            ) {
                                attachmentThumbnail(attachment)
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 4)
            }

            ComposerTextInput(
                text: $state.input,
                measuredHeight: $inputHeight,
                placeholder: state.isDictionaryMode ? "Type an English or Persian word…" : "Ask anything",
                onSubmit: {
                    if state.isDictionaryMode {
                        if state.dictionaryResult.didYouMean,
                           let suggested = state.dictionaryResult.primary?.word {
                            HapticsEngine.lightTap()
                            state.lookupDictionaryWord(suggested)
                        }
                    } else if state.canSend {
                        triggerSendWithChoreography()
                    }
                },
                onNewConversation: {
                    HapticsEngine.lightTap()
                    CuelumeEngine.shared.play(.tap, options: CuelumePlayOptions(emphasis: .subtle, input: .keyboard))
                    state.clearConversation()
                    NotificationCenter.default.post(name: .promptFloatFocusInput, object: nil)
                },
                onPasteImage: { data in
                    HapticsEngine.lightTap()
                    state.addImage(data: data)
                },
                onCancel: handleClosePanel
            )
            .frame(height: inputHeight)
            .padding(.horizontal, 8)
            .padding(.bottom, 1)

            HStack(alignment: .center, spacing: 4) {
                WindowDragRegion(onDoubleClick: resetWindowFrame)
                    .frame(maxWidth: .infinity, maxHeight: 28)

                if !state.responseLanguages.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(state.responseLanguages) { language in
                            let isActive = language.id == state.activeResponseLanguageID
                            let selectLang = {
                                if !isActive {
                                    HapticsEngine.lightTap()
                                }
                                withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                                    state.selectResponseLanguage(language)
                                }
                            }
                            Button(action: selectLang) {
                                Text(language.code)
                                    .font(.system(size: 10, weight: isActive ? .semibold : .regular, design: .rounded))
                                    .padding(.horizontal, 8)
                                    .frame(height: 26)
                                    .background {
                                        if isActive {
                                            Capsule()
                                                .fill(Color.white.opacity(0.145))
                                                .overlay {
                                                    Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
                                                }
                                                .matchedGeometryEffect(id: "activeLangCapsule", in: langCapsuleNamespace)
                                        }
                                    }
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(HoverButtonStyle(cornerRadius: 13))
                            .overlay {
                                TabClickHandler(onLeftClick: selectLang)
                            }
                            .foregroundStyle(isActive ? .primary : .secondary)
                            .help("Respond in \(language.name) · Scroll wheel to switch")
                            .accessibilityLabel("Respond in \(language.name)")
                            .accessibilityValue(isActive ? "Selected" : "Not selected")
                        }
                    }
                    .background {
                        ScrollWheelCatcher(thresholdPrecise: 16, cooldown: 0.105) { step in
                            withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                                _ = state.stepResponseLanguage(by: step)
                            }
                        }
                    }
                }

                Button {
                    HapticsEngine.lightTap()
                    openSettings()
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12, weight: .regular))
                        .frame(width: 28, height: 28)
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(HoverButtonStyle(cornerRadius: 8))
                .overlay {
                    TabClickHandler(onLeftClick: {
                        HapticsEngine.lightTap()
                        openSettings()
                    })
                }
                .foregroundStyle(.secondary)
                .help("Settings")

                Button {
                    showAttachmentOptions.toggle()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .regular))
                        .rotationEffect(.degrees(showAttachmentOptions && !reduceMotion ? 45 : 0))
                        .animation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion), value: showAttachmentOptions)
                        .frame(width: 28, height: 28)
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(HoverButtonStyle(cornerRadius: 8))
                .overlay {
                    TabClickHandler(onLeftClick: { showAttachmentOptions.toggle() })
                }
                .popover(isPresented: $showAttachmentOptions, arrowEdge: .bottom) {
                    attachmentOptions
                }
                .help("Attach an image")

                Button {
                    triggerSendWithChoreography()
                } label: {
                    ZStack {
                        Circle().fill(state.canSend ? Color.white : Color.white.opacity(0.1))
                        if state.isSending {
                            ProgressView().controlSize(.mini).tint(.black)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(state.canSend ? .black : .secondary)
                        }
                    }
                    .frame(width: 28, height: 28)
                    .scaleEffect(sendPopScale)
                    .animation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion), value: state.canSend)
                }
                .buttonStyle(HoverButtonStyle(cornerRadius: 14, hoverOpacity: 0.13))
                .overlay {
                    TabClickHandler(
                        isEnabled: state.canSend,
                        onLeftClick: {
                            if state.canSend {
                                triggerSendWithChoreography()
                            }
                        }
                    )
                }
                .disabled(!state.canSend)
                .help("Send (Return) · New line (Shift–Return)")
            }
            .padding(.horizontal, 4)
        }
        .animation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion), value: inputHeight)
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .padding(.top, 2)
    }

    private func triggerSendWithChoreography() {
        guard state.canSend else { return }
        HapticsEngine.mediumTap()
        CuelumeEngine.shared.play(.tap)
        if !reduceMotion {
            sendPopScale = 0.88
            withAnimation(MotionCurves.overshoot) {
                sendPopScale = 1.0
            }
        }
        Task { await state.send() }
    }

    private func attachmentThumbnail(_ attachment: ImageAttachment) -> some View {
        let isHovered = hoveredAttachmentID == attachment.id
        return ZStack(alignment: .topTrailing) {
            if let image = AttachmentPreviewCache.image(for: attachment) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 54, height: 39)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            Button {
                deletingAttachmentIDs.insert(attachment.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.75))
            }
            .buttonStyle(HoverButtonStyle(cornerRadius: 7, hoverOpacity: 0.15))
            .opacity(isHovered ? 1.0 : 0.0)
            .scaleEffect(isHovered || reduceMotion ? 1.0 : 0.82)
            .offset(x: 5, y: -5)
        }
        .padding(.top, 3)
        .padding(.trailing, 3)
        .onHover { hovering in
            withAnimation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion)) {
                hoveredAttachmentID = hovering ? attachment.id : (hoveredAttachmentID == attachment.id ? nil : hoveredAttachmentID)
            }
        }
    }

    private var attachmentOptions: some View {
        CenterLockedWheelPicker(
            header: "Attach image",
            options: [
                WheelPickerOption(id: "choose", title: "Choose Image…", badge: "File"),
                WheelPickerOption(id: "paste", title: "Paste Image", badge: "⌘V")
            ],
            initialID: "choose",
            origin: .bottom,
            width: 185,
            rowHeight: 30
        ) { selected in
            showAttachmentOptions = false
            DispatchQueue.main.async {
                if selected == "choose" {
                    chooseImage()
                } else {
                    pasteImage()
                }
            }
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .webP, .gif]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK {
            for url in panel.urls {
                if let data = try? Data(contentsOf: url) {
                    state.addImage(data: data, filename: url.lastPathComponent)
                }
            }
        }
    }

    private func pasteImage() {
        guard let data = imageData(from: NSPasteboard.general) else {
            state.errorMessage = "There is no image on the clipboard."
            return
        }
        state.addImage(data: data)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool = true) {
        DispatchQueue.main.async {
            if animated {
                withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo(bottomID, anchor: .bottom) }
            } else {
                proxy.scrollTo(bottomID, anchor: .bottom)
            }
        }
    }
}

private enum AttachmentPreviewCache {
    private static let cache: NSCache<NSUUID, NSImage> = {
        let cache = NSCache<NSUUID, NSImage>()
        cache.countLimit = 40
        cache.totalCostLimit = 128 * 1_024 * 1_024
        return cache
    }()

    static func image(for attachment: ImageAttachment) -> NSImage? {
        let key = attachment.id as NSUUID
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = NSImage(data: attachment.data) else { return nil }
        let size = image.representations.first.map { $0.pixelsWide * $0.pixelsHigh * 4 }
            ?? attachment.data.count
        cache.setObject(image, forKey: key, cost: size)
        return image
    }
}

func imageData(from pasteboard: NSPasteboard) -> Data? {
    if let data = encodedImageData(dataForType: { pasteboard.data(forType: $0) }) {
        return data
    }

    if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [
        .urlReadingFileURLsOnly: true,
        .urlReadingContentsConformToTypes: [UTType.image.identifier]
    ]) as? [URL],
       let firstURL = urls.first,
       let data = try? Data(contentsOf: firstURL),
       !data.isEmpty {
        return data
    }

    guard let image = NSImage(pasteboard: pasteboard),
          let tiff = image.tiffRepresentation,
          !tiff.isEmpty else { return nil }
    return tiff
}

func encodedImageData(
    dataForType: (NSPasteboard.PasteboardType) -> Data?
) -> Data? {
    let imageTypes: [NSPasteboard.PasteboardType] = [
        .png,
        .tiff,
        NSPasteboard.PasteboardType(UTType.jpeg.identifier),
        NSPasteboard.PasteboardType(UTType.webP.identifier),
        NSPasteboard.PasteboardType(UTType.gif.identifier)
    ]
    for type in imageTypes {
        if let data = dataForType(type), !data.isEmpty {
            return data
        }
    }
    return nil
}

struct ComposerTextInput: NSViewRepresentable {
    @Binding var text: String
    @Binding var measuredHeight: CGFloat
    var placeholder: String = "Ask anything"
    var onSubmit: () -> Void
    var onNewConversation: () -> Void
    var onPasteImage: (Data) -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true

        let textView = ComposerNSTextView()
        textView.delegate = context.coordinator
        textView.placeholderString = placeholder
        textView.onSubmit = onSubmit
        textView.onNewConversation = onNewConversation
        textView.onPasteImage = onPasteImage
        textView.onCancel = onCancel
        textView.onHeightChange = { [weak coordinator = context.coordinator] height in
            coordinator?.updateMeasuredHeight(height)
        }
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 13, weight: .regular)
        textView.textColor = .labelColor
        textView.insertionPointColor = .white
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.minSize = NSSize(width: 0, height: 20)
        textView.autoresizingMask = [.width]

        scrollView.documentView = textView
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? ComposerNSTextView else { return }
        textView.placeholderString = placeholder
        textView.onSubmit = onSubmit
        textView.onNewConversation = onNewConversation
        textView.onPasteImage = onPasteImage
        textView.onCancel = onCancel

        if textView.string != text {
            textView.string = text
            textView.applyWritingDirection()
            textView.needsDisplay = true
            textView.notifyHeightChange()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerTextInput
        weak var textView: ComposerNSTextView?
        private var focusObserver: NSObjectProtocol?
        private var keyWindowObserver: NSObjectProtocol?

        init(_ parent: ComposerTextInput) {
            self.parent = parent
            super.init()
            focusObserver = NotificationCenter.default.addObserver(
                forName: .promptFloatFocusInput,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.focusTextView()
                }
            }
            keyWindowObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let window = note.object as? NSWindow,
                          window === self?.textView?.window else { return }
                    self?.focusTextView()
                }
            }
        }

        deinit {
            if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) }
            if let keyWindowObserver { NotificationCenter.default.removeObserver(keyWindowObserver) }
        }

        @MainActor
        func focusTextView() {
            guard let textView, let window = textView.window else { return }
            if window.firstResponder !== textView {
                window.makeFirstResponder(textView)
            }
        }

        func updateMeasuredHeight(_ height: CGFloat) {
            if abs(parent.measuredHeight - height) > 0.5 {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if abs(self.parent.measuredHeight - height) > 0.5 {
                        self.parent.measuredHeight = height
                    }
                }
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? ComposerNSTextView else { return }
            textView.applyWritingDirection()
            textView.needsDisplay = true
            if parent.text != textView.string {
                parent.text = textView.string
            }
            textView.notifyHeightChange()
        }
    }
}

final class ComposerNSTextView: NSTextView {
    var placeholderString: String = "Ask anything"
    var onSubmit: (() -> Void)?
    var onNewConversation: (() -> Void)?
    var onPasteImage: ((Data) -> Void)?
    var onCancel: (() -> Void)?
    var onHeightChange: ((CGFloat) -> Void)?

    private static let minInputHeight: CGFloat = 20
    private static let maxInputHeight: CGFloat = 100

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self)
            self.notifyHeightChange()
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let oldWidth = frame.size.width
        super.setFrameSize(newSize)
        if abs(oldWidth - newSize.width) > 0.5 {
            notifyHeightChange()
        }
    }

    func notifyHeightChange() {
        let height = calculatedHeight()
        onHeightChange?(height)
    }

    func calculatedHeight() -> CGFloat {
        let activeFont = font ?? .systemFont(ofSize: 13, weight: .regular)
        let lineHeight = ceil(layoutManager?.defaultLineHeight(for: activeFont) ?? 16)
        let verticalInset = textContainerInset.height * 2

        guard !string.isEmpty,
              let layoutManager,
              let textContainer else {
            return Self.minInputHeight
        }

        layoutManager.ensureLayout(for: textContainer)
        var contentHeight = ceil(layoutManager.usedRect(for: textContainer).height)
        if contentHeight < lineHeight {
            contentHeight = lineHeight
        }
        let total = contentHeight + verticalInset
        return min(max(total, Self.minInputHeight), Self.maxInputHeight)
    }

    func applyWritingDirection() {
        let direction = TextFlow.direction(for: string)
        let isRTL = direction == .rightToLeft
        baseWritingDirection = isRTL ? .rightToLeft : .leftToRight
        alignment = isRTL ? .right : .left
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty else { return }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font ?? NSFont.systemFont(ofSize: 13, weight: .regular),
            .foregroundColor: NSColor.tertiaryLabelColor
        ]
        let origin = textContainerOrigin
        let rect = NSRect(
            x: origin.x + 1,
            y: origin.y,
            width: max(0, bounds.width - origin.x - 2),
            height: max(0, bounds.height - origin.y)
        )
        (placeholderString as NSString).draw(in: rect, withAttributes: attrs)
    }

    override func paste(_ sender: Any?) {
        if let data = imageData(from: .general) {
            onPasteImage?(data)
            return
        }
        super.paste(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let shortcutFlags = flags.intersection([.command, .control, .option, .shift])

        if shortcutFlags == .control && (event.charactersIgnoringModifiers?.lowercased() == "n" || event.keyCode == 45) {
            onNewConversation?()
            return true
        }
        if shortcutFlags == .command && (event.charactersIgnoringModifiers?.lowercased() == "v" || event.keyCode == 9) {
            paste(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let shortcutFlags = flags.intersection([.command, .control, .option, .shift])

        if shortcutFlags == .control && (event.charactersIgnoringModifiers?.lowercased() == "n" || event.keyCode == 45) {
            onNewConversation?()
            return
        }
        if event.keyCode == 53 { // Escape
            onCancel?()
            return
        }
        if (event.keyCode == 36 || event.keyCode == 76) && !hasMarkedText() { // Return / Enter
            if flags.contains(.shift) {
                CuelumeEngine.shared.handleTypeKeyDown(
                    keyCode: event.keyCode,
                    characters: "\n",
                    isARepeat: event.isARepeat,
                    modifierFlags: flags.rawValue
                )
                super.insertNewlineIgnoringFieldEditor(nil)
            } else {
                onSubmit?()
            }
            return
        }

        if !hasMarkedText() {
            let sel = selectedRange()
            let strLen = (string as NSString).length
            let canDel: Bool
            if sel.length > 0 {
                canDel = true
            } else if event.keyCode == 51 {
                canDel = sel.location > 0
            } else {
                canDel = sel.location < strLen
            }
            CuelumeEngine.shared.handleTypeKeyDown(
                keyCode: event.keyCode,
                characters: event.characters,
                isARepeat: event.isARepeat,
                modifierFlags: flags.rawValue,
                canDelete: canDel
            )
        }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        CuelumeEngine.shared.handleTypeKeyUp(keyCode: event.keyCode)
        super.keyUp(with: event)
    }
}

struct TabClickHandler: NSViewRepresentable {
    var isEnabled: Bool = true
    let onLeftClick: () -> Void
    var onRightClick: (() -> Void)? = nil
    var onHover: ((Bool) -> Void)? = nil
    var onDragBegan: (() -> Void)? = nil
    var onHorizontalDrag: ((CGFloat) -> Void)? = nil
    var onDragEnded: (() -> Void)? = nil

    func makeNSView(context: Context) -> TabClickNSView {
        let view = TabClickNSView()
        view.isEnabled = isEnabled
        view.onLeftClick = onLeftClick
        view.onRightClick = onRightClick
        view.onHover = onHover
        view.onDragBegan = onDragBegan
        view.onHorizontalDrag = onHorizontalDrag
        view.onDragEnded = onDragEnded
        return view
    }

    func updateNSView(_ nsView: TabClickNSView, context: Context) {
        nsView.isEnabled = isEnabled
        nsView.onLeftClick = onLeftClick
        nsView.onRightClick = onRightClick
        nsView.onHover = onHover
        nsView.onDragBegan = onDragBegan
        nsView.onHorizontalDrag = onHorizontalDrag
        nsView.onDragEnded = onDragEnded
    }
}

final class TabClickNSView: NSView {
    var isEnabled: Bool = true
    var onLeftClick: (() -> Void)?
    var onRightClick: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    var onDragBegan: (() -> Void)?
    var onHorizontalDrag: ((CGFloat) -> Void)?
    var onDragEnded: (() -> Void)?
    private var trackingAreaReference: NSTrackingArea?
    private var dragStartWindowX: CGFloat?
    private var isDraggingHorizontally = false

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        if let trackingAreaReference {
            removeTrackingArea(trackingAreaReference)
        }
        let tracking = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(tracking)
        trackingAreaReference = tracking
        super.updateTrackingAreas()
    }

    override func resetCursorRects() {
        if isEnabled {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        onHover?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHover?(false)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        if onHorizontalDrag != nil, event.window != nil {
            dragStartWindowX = event.locationInWindow.x
            isDraggingHorizontally = false
            return
        }
        onLeftClick?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled,
              let startX = dragStartWindowX,
              let onHorizontalDrag else { return }
        let deltaX = event.locationInWindow.x - startX
        if !isDraggingHorizontally, abs(deltaX) > 4.5 {
            isDraggingHorizontally = true
            onDragBegan?()
        }
        if isDraggingHorizontally {
            onHorizontalDrag(deltaX)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled, dragStartWindowX != nil else { return }
        defer {
            dragStartWindowX = nil
            isDraggingHorizontally = false
        }
        if isDraggingHorizontally {
            onDragEnded?()
        } else {
            let local = convert(event.locationInWindow, from: nil)
            if bounds.insetBy(dx: -4, dy: -4).contains(local) {
                onLeftClick?()
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        onRightClick?()
    }
}

struct WindowDragRegion: NSViewRepresentable {
    var onDoubleClick: () -> Void = {}

    func makeNSView(context: Context) -> WindowDragNSView {
        let view = WindowDragNSView()
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ nsView: WindowDragNSView, context: Context) {
        nsView.onDoubleClick = onDoubleClick
    }
}

final class WindowDragNSView: NSView {
    var onDoubleClick: (() -> Void)?

    override var mouseDownCanMoveWindow: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        window?.performDrag(with: event)
    }
}
