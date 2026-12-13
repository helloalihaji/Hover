import AppKit
import SwiftUI

struct PromptTabControl: NSViewRepresentable {
    let prompt: PromptTab
    let isSelected: Bool
    let onSelect: () -> Void
    let onEdit: () -> Void

    func makeNSView(context: Context) -> PromptTabNSView {
        PromptTabNSView()
    }

    func updateNSView(_ view: PromptTabNSView, context: Context) {
        view.configure(
            prompt: prompt,
            isSelected: isSelected,
            onSelect: onSelect,
            onEdit: onEdit
        )
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PromptTabNSView, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }
}

final class PromptTabNSView: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private var trackingAreaReference: NSTrackingArea?
    private var isSelected = false
    private var isHovering = false
    private var onSelect: (() -> Void)?
    private var onEdit: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 13
        layer?.cornerCurve = .continuous

        titleLabel.font = .systemFont(ofSize: 11, weight: .regular)
        titleLabel.lineBreakMode = .byClipping
        titleLabel.maximumNumberOfLines = 1
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        addSubview(titleLabel)

        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var intrinsicContentSize: NSSize {
        let titleWidth = ceil(titleLabel.intrinsicContentSize.width)
        return NSSize(width: titleWidth + 18, height: 26)
    }

    override func layout() {
        super.layout()
        titleLabel.frame = NSRect(x: 9, y: 5, width: max(0, bounds.width - 18), height: 16)
    }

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
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        refreshAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        refreshAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        onSelect?()
    }

    override func rightMouseDown(with event: NSEvent) {
        onEdit?()
    }

    func configure(
        prompt: PromptTab,
        isSelected: Bool,
        onSelect: @escaping () -> Void,
        onEdit: @escaping () -> Void
    ) {
        if titleLabel.stringValue != prompt.name {
            titleLabel.stringValue = prompt.name
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
        self.isSelected = isSelected
        self.onSelect = onSelect
        self.onEdit = onEdit
        toolTip = "\(prompt.name) · Right-click to edit"
        setAccessibilityLabel(prompt.name)
        refreshAppearance()
    }

    private func refreshAppearance() {
        let opacity: CGFloat
        if isSelected {
            opacity = isHovering ? 0.19 : 0.14
        } else {
            opacity = isHovering ? 0.085 : 0
        }
        layer?.backgroundColor = NSColor.white.withAlphaComponent(opacity).cgColor
        titleLabel.textColor = isSelected ? .labelColor : .secondaryLabelColor
    }
}
