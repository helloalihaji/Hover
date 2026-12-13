import AppKit
import AVFoundation
import SwiftUI

@MainActor
private final class DictionarySpeechPlayer {
    static let shared = DictionarySpeechPlayer()
    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ text: String, language: String) {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        utterance.rate = 0.47
        synthesizer.speak(utterance)
    }
}

struct DictionaryResultsView: View {
    let result: DictionaryLookupResult
    var recentItems: [RecentDictionaryItem] = []
    let onSelectWord: (String) -> Void
    var onSelectRecentWord: (String) -> Void = { _ in }
    var onRemoveRecentItem: (String) -> Void = { _ in }
    var onClearRecentItems: () -> Void = {}
    var onDoubleClickHeader: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredRecentID: String?
    @State private var hoveredRelatedID: Int?
    @State private var deletingRecentIDs: Set<String> = []
    @State private var isClearingAll = false
    @State private var speakerPulse = false
    @State private var cardHovered = false

    var body: some View {
        if result.query.isEmpty {
            if recentItems.isEmpty {
                emptyPlaceholderView
            } else {
                recentSearchesView
            }
        } else if let primary = result.primary {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if result.didYouMean {
                        matchNoticeBadge(
                            icon: "wand.and.stars",
                            text: "Closest match for “\(result.query)”",
                            tint: .orange
                        )
                    } else if case .lemma = primary.matchKind,
                              primary.word.caseInsensitiveCompare(result.query) != .orderedSame {
                        matchNoticeBadge(
                            icon: "arrow.turn.down.right",
                            text: "Root entry for “\(result.query)”",
                            tint: .secondary
                        )
                    }

                    primaryEntryCard(primary)

                    if !result.related.isEmpty {
                        relatedSection(result.related)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ZStack {
                WindowDragRegion(onDoubleClick: onDoubleClickHeader)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: 5) {
                    Text("No close dictionary match for “\(result.query)”")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Check spelling or switch to Translate / Ask for full sentences")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(.tertiary)
                }
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func matchNoticeBadge(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .medium))
            Text(text)
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(tint.opacity(0.11), in: Capsule())
        .environment(\.layoutDirection, .leftToRight)
    }

    private func primaryEntryCard(_ entry: DictionaryEntry) -> some View {
        let meaningsDirection: LayoutDirection = entry.direction == .enToFa ? .rightToLeft : .leftToRight
        let hasBothSections = !entry.meanings.isEmpty && !entry.englishDefinitions.isEmpty

        return VStack(alignment: .leading, spacing: 9) {
            entryHeaderRow(entry)

            if !entry.meanings.isEmpty {
                Divider().overlay(Color.white.opacity(0.07))
                if hasBothSections {
                    sectionHeader("PERSIAN · فارسی")
                }
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(entry.meanings.indices, id: \.self) { index in
                        meaningRow(
                            index: index,
                            meaning: entry.meanings[index],
                            direction: meaningsDirection
                        )
                    }
                }
            }

            if !entry.englishDefinitions.isEmpty {
                Divider().overlay(Color.white.opacity(0.07))
                sectionHeader("ENGLISH")
                VStack(alignment: .leading, spacing: 5.5) {
                    ForEach(entry.englishDefinitions.indices, id: \.self) { index in
                        englishDefinitionRow(
                            index: index,
                            definition: entry.englishDefinitions[index]
                        )
                    }
                }
            }

            if !entry.examples.isEmpty {
                Divider().overlay(Color.white.opacity(0.07))
                sectionHeader("EXAMPLES · مثال")
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(entry.examples.indices, id: \.self) { index in
                        exampleRow(
                            example: entry.examples[index],
                            headword: entry.word
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.white.opacity(cardHovered ? 0.11 : 0.07), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onHover { hovering in
            withAnimation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion)) {
                cardHovered = hovering
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
            .tracking(0.4)
            .foregroundStyle(.tertiary)
            .environment(\.layoutDirection, .leftToRight)
    }

    private func copyPayload(for entry: DictionaryEntry) -> String {
        let separator = entry.direction == .enToFa ? "، " : ", "
        let meaningsPart = entry.meanings.joined(separator: separator)
        let enPart = entry.englishDefinitions
            .map { $0.pos.isEmpty ? "• \($0.text)" : "• (\($0.pos)) \($0.text)" }
            .joined(separator: "\n")
        if !meaningsPart.isEmpty && !enPart.isEmpty {
            return "\(meaningsPart)\n\(enPart)"
        }
        return !meaningsPart.isEmpty ? meaningsPart : enPart
    }

    private func entryHeaderRow(_ entry: DictionaryEntry) -> some View {
        let headwordDirection = TextFlow.direction(for: entry.word)
        let allMeaningsText = copyPayload(for: entry)

        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(entry.word)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .environment(\.layoutDirection, headwordDirection)

            if !entry.pronunciation.isEmpty {
                Text(entry.pronunciation)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            if !entry.partOfSpeech.isEmpty {
                Text(entry.partOfSpeech)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.08), in: Capsule())
            }

            Spacer(minLength: 4)

            // Progressive disclosure: direction badge subtly recedes at rest, brightens on hover
            Text(entry.badgeLabel)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Color.white.opacity(0.06), in: Capsule())
                .opacity(cardHovered ? 0.95 : 0.52)

            if entry.direction == .enToFa {
                let speakAction = {
                    HapticsEngine.lightTap()
                    DictionarySpeechPlayer.shared.speak(entry.word, language: "en-US")
                    if !reduceMotion {
                        speakerPulse = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                            speakerPulse = false
                        }
                    }
                }
                Button(action: speakAction) {
                    Image(systemName: speakerPulse ? "speaker.wave.3.fill" : "speaker.wave.2")
                        .font(.system(size: 10.5, weight: .regular))
                        .frame(width: 22, height: 22)
                        .scaleEffect(speakerPulse ? 1.12 : 1.0)
                        .animation(MotionCurves.overshoot, value: speakerPulse)
                }
                .buttonStyle(HoverButtonStyle(cornerRadius: 6))
                .overlay {
                    TabClickHandler(onLeftClick: speakAction)
                }
                .foregroundStyle(speakerPulse ? .primary : .secondary)
                .help("Pronounce word")
            }

            ChoreographedCopyButton(
                title: nil,
                idleSymbol: "doc.on.doc",
                cornerRadius: 6,
                height: 22,
                useTabClickOverlay: true
            ) {
                copyToClipboard(allMeaningsText)
            }
            .help("Copy meanings")
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func meaningRow(index: Int, meaning: String, direction: LayoutDirection) -> some View {
        let isFirst = index == 0
        let textWeight: Font.Weight = isFirst ? .medium : .regular
        let textColor: Color = isFirst ? .primary : Color.white.opacity(0.86)

        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text("\(index + 1).")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.tertiary)
                .frame(minWidth: 15, alignment: .leading)
            Text(meaning)
                .font(.system(size: 13, weight: textWeight))
                .foregroundStyle(textColor)
                .lineSpacing(2)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, direction)
    }

    private func englishDefinitionRow(index: Int, definition: EnglishDefinition) -> some View {
        let isFirst = index == 0
        let textWeight: Font.Weight = isFirst ? .medium : .regular
        let textColor: Color = isFirst ? .primary : Color.white.opacity(0.84)

        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text("\(index + 1).")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.tertiary)
                .frame(minWidth: 15, alignment: .leading)

            if !definition.pos.isEmpty {
                Text(definition.pos)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.white.opacity(0.07), in: Capsule())
            }

            Text(definition.text)
                .font(.system(size: 12.5, weight: textWeight))
                .foregroundStyle(textColor)
                .lineSpacing(2)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func relatedSection(_ items: [DictionaryEntry]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(result.didYouMean ? "Other close matches" : "Related words")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 2)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(items) { item in
                        relatedChip(item)
                    }
                }
                .padding(.vertical, 1)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func relatedChip(_ item: DictionaryEntry) -> some View {
        let preview = item.meanings.first ?? item.englishDefinitions.first?.text ?? ""
        let isHovered = hoveredRelatedID == item.id
        return HStack(spacing: 5) {
            Text(item.word)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.primary)
            if !preview.isEmpty {
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(preview)
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 25)
        .background(.white.opacity(isHovered ? 0.115 : 0.06), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(Color.white.opacity(isHovered ? 0.12 : 0.04), lineWidth: 0.75)
                .allowsHitTesting(false)
        }
        .scaleEffect(isHovered && !reduceMotion ? 1.02 : 1.0)
        .animation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion), value: isHovered)
        .overlay {
            TabClickHandler(
                onLeftClick: {
                    HapticsEngine.lightTap()
                    onSelectWord(item.word)
                },
                onHover: { hovering in
                    hoveredRelatedID = hovering ? item.id : (hoveredRelatedID == item.id ? nil : hoveredRelatedID)
                }
            )
        }
        .help("Look up \(item.word)")
    }

    private var emptyPlaceholderView: some View {
        ZStack {
            WindowDragRegion(onDoubleClick: onDoubleClickHeader)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "character.book.closed")
                        .font(.system(size: 12, weight: .medium))
                    Text("Offline Dictionary · EN ↔ FA & EN")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(.secondary)

                Text("Type any English or Persian word — close spellings match live")
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(.tertiary)
            }
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var recentSearchesView: some View {
        let clearAction = {
            guard !isClearingAll else { return }
            HapticsEngine.mediumTap()
            CuelumeEngine.shared.play(.close, options: CuelumePlayOptions(emphasis: .strong))
            isClearingAll = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                isClearingAll = false
                deletingRecentIDs.removeAll()
                onClearRecentItems()
            }
        }

        return ZStack(alignment: .topLeading) {
            WindowDragRegion(onDoubleClick: onDoubleClickHeader)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Recent Searches")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(action: clearAction) {
                        Text("Clear")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(HoverButtonStyle(cornerRadius: 6))
                    .overlay {
                        TabClickHandler(onLeftClick: clearAction)
                    }
                    .foregroundStyle(.tertiary)
                    .help("Clear all recent searches")
                }
                .padding(.horizontal, 2)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(recentItems) { item in
                            DisintegratingRowContainer(
                                isDeleting: deletingRecentIDs.contains(item.id) || isClearingAll,
                                playDeleteSound: !isClearingAll,
                                onFinishDelete: {
                                    deletingRecentIDs.remove(item.id)
                                    if !isClearingAll {
                                        onRemoveRecentItem(item.id)
                                    }
                                }
                            ) {
                                recentItemRow(item)
                            }
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .environment(\.layoutDirection, .leftToRight)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func recentItemRow(_ item: RecentDictionaryItem) -> some View {
        let isHovered = hoveredRecentID == item.id
        let triggerDelete = {
            guard !deletingRecentIDs.contains(item.id) else { return }
            deletingRecentIDs.insert(item.id)
        }

        return HStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(item.word)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if !item.preview.isEmpty {
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(item.preview)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .overlay {
                TabClickHandler(onLeftClick: {
                    HapticsEngine.lightTap()
                    onSelectRecentWord(item.word)
                })
            }

            // Progressive disclosure: direction badge & delete icon glide out smoothly on hover
            HStack(spacing: 5) {
                Text(item.direction.badgeTitle)
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.06), in: Capsule())
                    .fixedSize()

                Button(action: triggerDelete) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .medium))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(HoverButtonStyle(cornerRadius: 6))
                .overlay {
                    TabClickHandler(onLeftClick: triggerDelete)
                }
                .foregroundStyle(.secondary)
                .help("Remove from recent")
            }
            .frame(maxWidth: isHovered ? 92 : 0, alignment: .trailing)
            .opacity(isHovered ? 1 : 0)
            .clipped()
        }
        .padding(.leading, 11)
        .padding(.trailing, isHovered ? 7 : 10)
        .frame(height: 31)
        .background(
            Color.white.opacity(isHovered ? 0.08 : 0.05),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.white.opacity(isHovered ? 0.10 : 0.05), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onHover { hovering in
            withAnimation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion)) {
                if hovering {
                    hoveredRecentID = item.id
                } else if hoveredRecentID == item.id {
                    hoveredRecentID = nil
                }
            }
        }
    }

    private func exampleRow(example: DictionaryExample, headword: String) -> some View {
        let primaryDir = TextFlow.direction(for: example.text)
        let secondaryDir = TextFlow.direction(for: example.translation)

        return HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.white.opacity(0.2))
                .frame(width: 2)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 2.5) {
                Text(highlightedExample(example.text, headword: headword))
                    .font(.system(size: 12, weight: .regular))
                    .lineSpacing(1.5)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, primaryDir)

                if !example.translation.isEmpty {
                    Text(example.translation)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineSpacing(1.5)
                        .multilineTextAlignment(.leading)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, secondaryDir)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, primaryDir)
    }

    private func highlightedExample(_ sentence: String, headword: String) -> AttributedString {
        var attributed = AttributedString(sentence)
        attributed.foregroundColor = Color.white.opacity(0.78)
        let target = headword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard target.count >= 2 else { return attributed }

        var searchRange = attributed.startIndex..<attributed.endIndex
        while let range = attributed[searchRange].range(of: target, options: [.caseInsensitive, .diacriticInsensitive]) {
            attributed[range].foregroundColor = .primary
            attributed[range].inlinePresentationIntent = .stronglyEmphasized
            searchRange = range.upperBound..<attributed.endIndex
        }
        return attributed
    }

    private func copyToClipboard(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
}
