import Foundation
import SwiftUI

struct RichTextView: View {
    @StateObject private var document: Document

    init(markdown: String) {
        _document = StateObject(wrappedValue: Document(markdown: markdown))
    }

    static func renderedBlockCount(for markdown: String) -> Int {
        blocks(from: markdown).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(document.blocks) { block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .environment(\.layoutDirection, document.direction)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: Block) -> some View {
        switch block.kind {
        case .paragraph(let content):
            Text(content.attributed)
                .font(.system(size: 13, weight: .regular))
                .lineSpacing(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, content.direction)
        case .heading(let level, let content):
            Text(content.attributed)
                .font(.system(size: headingSize(level), weight: .semibold))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, content.direction)
                .padding(.top, level == 1 ? 3 : 1)
        case .bullet(let content):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("•").font(.system(size: 12, weight: .semibold))
                Text(content.attributed)
                    .font(.system(size: 13, weight: .regular))
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
            }
            .environment(\.layoutDirection, content.direction)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 2)
        case .numbered(let number, let content):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("\(number).")
                    .font(.system(size: 12, weight: .regular, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 17, alignment: .trailing)
                Text(content.attributed)
                    .font(.system(size: 13, weight: .regular))
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
            }
            .environment(\.layoutDirection, content.direction)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .quote(let content):
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.secondary.opacity(0.5))
                    .frame(width: 3)
                Text(content.attributed)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
            }
            .environment(\.layoutDirection, content.direction)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 1)
        case .code(let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(9)
            }
            .environment(\.layoutDirection, .leftToRight)
            .background(.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(.white.opacity(0.08))
            }
        case .divider:
            Divider().opacity(0.55).padding(.vertical, 3)
        }
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 19
        case 2: return 16
        default: return 14
        }
    }

    private final class Document: ObservableObject {
        let direction: LayoutDirection
        let blocks: [Block]

        init(markdown: String) {
            direction = TextFlow.direction(for: markdown)
            blocks = RichTextView.blocks(from: markdown)
        }
    }
}

private extension RichTextView {
    struct Block: Identifiable {
        let id: Int
        let kind: Kind
    }

    struct InlineContent {
        let attributed: AttributedString
        let direction: LayoutDirection

        init(_ text: String, parseMarkdown: Bool = true) {
            if parseMarkdown {
                let options = AttributedString.MarkdownParsingOptions(
                    interpretedSyntax: .inlineOnlyPreservingWhitespace,
                    failurePolicy: .returnPartiallyParsedIfPossible
                )
                attributed = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
            } else {
                attributed = AttributedString(text)
            }
            direction = TextFlow.direction(for: text)
        }
    }

    enum Kind {
        case paragraph(InlineContent)
        case heading(Int, InlineContent)
        case bullet(InlineContent)
        case numbered(Int, InlineContent)
        case quote(InlineContent)
        case code(String)
        case divider
    }

    static func blocks(from markdown: String) -> [Block] {
        // A response with thousands of Markdown blocks would otherwise create
        // thousands of SwiftUI views. Keep very large results as one selectable
        // text view so the complete answer remains responsive and copyable.
        if markdown.utf8.count > 100_000 {
            return [Block(id: 0, kind: .paragraph(InlineContent(markdown, parseMarkdown: false)))]
        }

        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var kinds: [Kind] = []
        var paragraph: [String] = []
        var code: [String] = []
        var insideCode = false

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            kinds.append(.paragraph(InlineContent(paragraph.joined(separator: "\n"))))
            paragraph.removeAll()
        }

        func flushCode() {
            kinds.append(.code(code.joined(separator: "\n")))
            code.removeAll()
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if insideCode { flushCode() } else { flushParagraph() }
                insideCode.toggle()
                continue
            }
            if insideCode {
                code.append(line)
                continue
            }
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                kinds.append(.divider)
                continue
            }
            if let heading = heading(from: trimmed) {
                flushParagraph()
                kinds.append(.heading(heading.level, InlineContent(heading.text)))
                continue
            }
            if let bullet = listItem(from: trimmed, prefixes: ["- ", "* ", "+ "]) {
                flushParagraph()
                kinds.append(.bullet(InlineContent(bullet)))
                continue
            }
            if let numbered = numberedItem(from: trimmed) {
                flushParagraph()
                kinds.append(.numbered(numbered.number, InlineContent(numbered.text)))
                continue
            }
            if trimmed.hasPrefix("> ") {
                flushParagraph()
                kinds.append(.quote(InlineContent(String(trimmed.dropFirst(2)))))
                continue
            }
            paragraph.append(trimmed)
        }

        flushParagraph()
        if insideCode || !code.isEmpty { flushCode() }
        return kinds.enumerated().map { Block(id: $0.offset, kind: $0.element) }
    }

    static func heading(from line: String) -> (level: Int, text: String)? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes), line.dropFirst(hashes).hasPrefix(" ") else { return nil }
        return (hashes, String(line.dropFirst(hashes + 1)))
    }

    static func listItem(from line: String, prefixes: [String]) -> String? {
        guard let prefix = prefixes.first(where: line.hasPrefix) else { return nil }
        return String(line.dropFirst(prefix.count))
    }

    static func numberedItem(from line: String) -> (number: Int, text: String)? {
        guard let dot = line.firstIndex(of: "."),
              line.index(after: dot) < line.endIndex,
              line[line.index(after: dot)] == " ",
              let number = Int(line[..<dot]) else { return nil }
        return (number, String(line[line.index(dot, offsetBy: 2)...]))
    }
}

enum TextFlow {
    static func direction(for text: String) -> LayoutDirection {
        for scalar in text.unicodeScalars {
            if isRightToLeft(scalar.value) { return .rightToLeft }
            if scalar.properties.isAlphabetic { return .leftToRight }
        }
        return .leftToRight
    }

    private static func isRightToLeft(_ value: UInt32) -> Bool {
        (0x0590...0x08FF).contains(value)
            || (0xFB1D...0xFDFF).contains(value)
            || (0xFE70...0xFEFF).contains(value)
            || (0x10800...0x10FFF).contains(value)
            || (0x1E800...0x1EEFF).contains(value)
    }
}
