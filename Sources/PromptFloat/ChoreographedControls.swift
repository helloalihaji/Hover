import AppKit
import SwiftUI

struct CheckmarkStrokeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let start = CGPoint(x: rect.minX + rect.width * 0.16, y: rect.minY + rect.height * 0.53)
        let mid = CGPoint(x: rect.minX + rect.width * 0.42, y: rect.minY + rect.height * 0.79)
        let end = CGPoint(x: rect.minX + rect.width * 0.85, y: rect.minY + rect.height * 0.23)
        path.move(to: start)
        path.addLine(to: mid)
        path.addLine(to: end)
        return path
    }
}

struct AnimatedStrokeCheckmark: View {
    var isChecked: Bool
    var size: CGFloat = 11
    var lineWidth: CGFloat = 1.65
    var color: Color = Color(red: 0.30, green: 0.85, blue: 0.52)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var trimEnd: CGFloat = 0
    @State private var haloScale: CGFloat = 0.6
    @State private var haloOpacity: Double = 0

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(color.opacity(haloOpacity), lineWidth: 1.1)
                .frame(width: size * 1.65, height: size * 1.65)
                .scaleEffect(haloScale)

            CheckmarkStrokeShape()
                .trim(from: 0, to: trimEnd)
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                )
                .frame(width: size, height: size)
                .scaleEffect(isChecked ? 1.0 : 0.72)
        }
        .onAppear {
            if isChecked {
                trimEnd = 1
            }
        }
        .onChange(of: isChecked) { _, checked in
            if checked {
                if reduceMotion {
                    trimEnd = 1
                    haloOpacity = 0
                } else {
                    trimEnd = 0
                    haloScale = 0.65
                    haloOpacity = 0.55
                    withAnimation(MotionCurves.out) {
                        trimEnd = 1
                    }
                    withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.26)) {
                        haloScale = 1.32
                        haloOpacity = 0
                    }
                }
            } else {
                withAnimation(MotionCurves.outFast) {
                    trimEnd = 0
                    haloOpacity = 0
                }
            }
        }
    }
}

struct AnimatableCollapseModifier: AnimatableModifier {
    var progress: CGFloat // 1 = full height, 0 = collapsed
    var alignment: Alignment = .top

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .opacity(Double(max(0, min(1, progress * 1.25))))
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: MeasuredRowSizeKey.self, value: proxy.size)
                }
            )
            .modifier(CollapseFrameReader(progress: progress, alignment: alignment))
    }
}

private struct MeasuredRowSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.height > 0 { value = next }
    }
}

private struct CollapseFrameReader: ViewModifier {
    let progress: CGFloat
    let alignment: Alignment
    @State private var naturalSize: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(MeasuredRowSizeKey.self) { size in
                if size.height > 0, progress > 0.98 {
                    naturalSize = size
                }
            }
            .frame(
                height: naturalSize.height > 0 && progress < 0.999
                    ? max(0, naturalSize.height * progress)
                    : nil,
                alignment: alignment
            )
            .clipped()
    }
}

struct DisintegrationBurstCanvas: View {
    let startTime: TimeInterval

    private struct SeedParticle {
        let xNorm: CGFloat
        let yNorm: CGFloat
        let vx: CGFloat
        let vy: CGFloat
        let radius: CGFloat
        let tintWhite: Double
    }

    private static let seeds: [SeedParticle] = (0..<20).map { idx in
        let t = CGFloat(idx) / 19.0
        let angle = Double(idx) * 2.39996 // golden angle distribution
        let speed = CGFloat(16 + (idx % 5) * 7)
        return SeedParticle(
            xNorm: 0.08 + t * 0.84,
            yNorm: 0.25 + CGFloat((idx * 37) % 50) / 100.0,
            vx: CGFloat(cos(angle)) * speed,
            vy: CGFloat(sin(angle)) * (speed * 0.68) - 9,
            radius: CGFloat(1.2 + Double(idx % 3) * 0.55),
            tintWhite: 0.65 + Double(idx % 4) * 0.1
        )
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            Canvas { context, size in
                let elapsed = max(0, timeline.date.timeIntervalSinceReferenceDate - startTime)
                let duration = 0.22
                guard elapsed < duration else { return }
                let p = CGFloat(elapsed / duration)
                let fade = Double(1.0 - p * p)

                for seed in Self.seeds {
                    let x = seed.xNorm * size.width + seed.vx * p
                    let y = seed.yNorm * size.height + seed.vy * p + 18 * p * p
                    let r = max(0.4, seed.radius * (1.0 - p * 0.45))
                    let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                    context.opacity = fade * seed.tintWhite
                    context.fill(Path(ellipseIn: rect), with: .color(.white))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct ChoreographedCopyButton: View {
    var title: String? = nil
    var idleSymbol: String = "doc.on.doc"
    var cornerRadius: CGFloat = 6
    var height: CGFloat = 22
    var useTabClickOverlay: Bool = false
    let onCopy: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isCopied = false
    @State private var popScale: CGFloat = 1.0
    @State private var resetGeneration: Int = 0

    var body: some View {
        Button(action: triggerCopy) {
            HStack(spacing: 4.5) {
                ZStack {
                    Image(systemName: idleSymbol)
                        .font(.system(size: title == nil ? 10.5 : 9.5, weight: .regular))
                        .opacity(isCopied ? 0 : 1)
                        .scaleEffect(isCopied ? 0.55 : 1.0)
                        .blur(radius: isCopied && !reduceMotion ? 2 : 0)

                    AnimatedStrokeCheckmark(
                        isChecked: isCopied,
                        size: title == nil ? 10.5 : 9.5,
                        lineWidth: 1.65
                    )
                    .opacity(isCopied ? 1 : 0)
                }
                .frame(width: 13, height: 13)

                if let title {
                    Text(isCopied ? "Copied" : title)
                        .font(.system(size: 9.5, weight: isCopied ? .medium : .regular))
                        .contentTransition(.opacity)
                }
            }
            .padding(.horizontal, title == nil ? 4.5 : 6.5)
            .frame(minWidth: title == nil ? height : nil, minHeight: height, maxHeight: height)
            .scaleEffect(popScale)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: cornerRadius))
        .overlay {
            if useTabClickOverlay {
                TabClickHandler(onLeftClick: triggerCopy)
            }
        }
        .foregroundStyle(isCopied ? Color(red: 0.30, green: 0.85, blue: 0.52) : Color.secondary)
    }

    private func triggerCopy() {
        onCopy()
        HapticsEngine.mediumTap()
        CuelumeEngine.shared.play(.success, options: CuelumePlayOptions(emphasis: .subtle))
        resetGeneration &+= 1
        let currentGen = resetGeneration

        if reduceMotion {
            withAnimation(.easeOut(duration: 0.12)) {
                isCopied = true
            }
        } else {
            popScale = 0.86
            withAnimation(MotionCurves.overshoot) {
                isCopied = true
                popScale = 1.0
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.35) {
            guard currentGen == resetGeneration else { return }
            withAnimation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion)) {
                isCopied = false
            }
        }
    }
}

struct DisintegratingRowContainer<Content: View>: View {
    let isDeleting: Bool
    var playDeleteSound: Bool = true
    let onFinishDelete: () -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rowScale: CGFloat = 1.0
    @State private var contentOpacity: Double = 1.0
    @State private var contentBlur: CGFloat = 0
    @State private var collapseProgress: CGFloat = 1.0
    @State private var burstStartTime: TimeInterval?
    @State private var didStartSequence = false

    var body: some View {
        ZStack {
            content()
                .scaleEffect(rowScale)
                .blur(radius: contentBlur)
                .opacity(contentOpacity)

            if let burstStartTime, !reduceMotion {
                DisintegrationBurstCanvas(startTime: burstStartTime)
            }
        }
        .modifier(AnimatableCollapseModifier(progress: collapseProgress))
        .onChange(of: isDeleting) { _, deleting in
            guard deleting, !didStartSequence else { return }
            runDeleteChoreography()
        }
        .onAppear {
            if isDeleting, !didStartSequence {
                runDeleteChoreography()
            }
        }
    }

    private func runDeleteChoreography() {
        didStartSequence = true
        HapticsEngine.lightTap()
        if playDeleteSound {
            CuelumeEngine.shared.play(.close, options: CuelumePlayOptions(emphasis: .strong))
        }

        if reduceMotion {
            withAnimation(.easeOut(duration: 0.14)) {
                contentOpacity = 0
                collapseProgress = 0
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                onFinishDelete()
            }
            return
        }

        // Step 1: Tactile spring pop on trigger
        withAnimation(MotionCurves.overshoot) {
            rowScale = 1.018
        }

        // Step 2: Particle disintegration + vaporize blur
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) {
            burstStartTime = Date().timeIntervalSinceReferenceDate
            withAnimation(MotionCurves.out) {
                rowScale = 0.955
                contentBlur = 4.5
                contentOpacity = 0
            }
        }

        // Step 3: Smooth height/opacity collapse so siblings glide into place
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.095) {
            withAnimation(MotionCurves.collapse) {
                collapseProgress = 0
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.255) {
            onFinishDelete()
        }
    }
}

struct OriginAwarePopoverSurface<Content: View>: View {
    var origin: UnitPoint = .bottom
    var triggerHapticOnAppear: Bool = true
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        content()
            .scaleEffect(appeared ? 1.0 : (reduceMotion ? 0.98 : 0.91), anchor: origin)
            .blur(radius: appeared || reduceMotion ? 0 : 4.5)
            .opacity(appeared ? 1.0 : 0.0)
            .onAppear {
                if triggerHapticOnAppear {
                    HapticsEngine.lightTap()
                    CuelumeEngine.shared.play(.open, options: CuelumePlayOptions(emphasis: .subtle))
                }
                withAnimation(MotionCurves.resolved(MotionCurves.out, reduceMotion: reduceMotion)) {
                    appeared = true
                }
            }
    }
}

struct WheelPickerOption<ID: Hashable>: Identifiable, Equatable {
    let id: ID
    let title: String
    var subtitle: String = ""
    var badge: String = ""
}

struct CenterLockedWheelPicker<ID: Hashable>: View {
    let header: String
    let options: [WheelPickerOption<ID>]
    let initialID: ID
    var origin: UnitPoint = .top
    var width: CGFloat = 230
    var rowHeight: CGFloat = 32
    var soundTheme: CuelumeTheme? = nil
    let onCommit: (ID) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activeIndex: Int = 0
    @State private var didAppear = false

    private var visibleViewportHeight: CGFloat {
        let slots = min(max(options.count, 1), 5)
        return slots <= 2 ? CGFloat(slots) * rowHeight + 8 : rowHeight * 3.5
    }

    private var centeredOffset: CGFloat {
        guard options.count > 2 else { return 0 }
        let centerSlotY = visibleViewportHeight / 2.0
        let activeCenterY = CGFloat(activeIndex) * rowHeight + (rowHeight / 2.0)
        return centerSlotY - activeCenterY
    }

    var body: some View {
        OriginAwarePopoverSurface(origin: origin) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(header)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if options.count > 1 {
                        Text("Scroll · Click")
                            .font(.system(size: 9, weight: .regular, design: .rounded))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.top, 4)

                ZStack(alignment: .top) {
                    if options.count > 2 {
                        // Center-locked active lens
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.white.opacity(0.11))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
                            }
                            .frame(height: rowHeight)
                            .offset(y: (visibleViewportHeight - rowHeight) / 2.0)
                            .allowsHitTesting(false)
                    }

                    VStack(spacing: 0) {
                        ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                            wheelOptionRow(option: option, index: index)
                        }
                    }
                    .offset(y: centeredOffset)
                    .animation(
                        MotionCurves.resolved(MotionCurves.interactive, reduceMotion: reduceMotion),
                        value: activeIndex
                    )
                }
                .frame(height: visibleViewportHeight, alignment: .top)
                .clipped()
                .background {
                    ScrollWheelCatcher(thresholdPrecise: 15, cooldown: 0.095) { step in
                        stepSelection(by: step)
                    }
                }
            }
            .padding(6)
            .frame(width: width)
            .preferredColorScheme(.dark)
        }
        .onAppear {
            if !didAppear {
                didAppear = true
                if let idx = options.firstIndex(where: { $0.id == initialID }) {
                    activeIndex = idx
                }
            }
        }
    }

    private func stepSelection(by delta: Int) {
        guard !options.isEmpty else { return }
        let next = max(0, min(options.count - 1, activeIndex + delta))
        if next != activeIndex {
            activeIndex = next
            CuelumeEngine.shared.play(
                .select,
                options: CuelumePlayOptions(
                    emphasis: .subtle,
                    direction: delta > 0 ? .forward : .back,
                    theme: soundTheme
                )
            )
        }
    }

    private func wheelOptionRow(option: WheelPickerOption<ID>, index: Int) -> some View {
        let distance = abs(index - activeIndex)
        let isFocused = index == activeIndex
        let rowScale: CGFloat = options.count > 2 ? (isFocused ? 1.0 : max(0.94, 1.0 - CGFloat(distance) * 0.035)) : 1.0
        let rowOpacity: Double = options.count > 2 ? (isFocused ? 1.0 : max(0.42, 1.0 - Double(distance) * 0.3)) : 1.0

        return Button {
            let dir: CuelumeDirection? = index > activeIndex ? .forward : (index < activeIndex ? .back : nil)
            activeIndex = index
            HapticsEngine.mediumTap()
            CuelumeEngine.shared.play(
                .select,
                options: CuelumePlayOptions(direction: dir, theme: soundTheme)
            )
            onCommit(option.id)
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(option.title)
                        .font(.system(size: 11.5, weight: isFocused ? .semibold : .regular))
                        .foregroundStyle(isFocused ? .primary : .secondary)
                        .lineLimit(1)
                    if !option.subtitle.isEmpty {
                        Text(option.subtitle)
                            .font(.system(size: 9.5, weight: .regular))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if !option.badge.isEmpty {
                    Text(option.badge)
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                if option.id == initialID {
                    AnimatedStrokeCheckmark(isChecked: true, size: 10, lineWidth: 1.5)
                }
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight, alignment: .leading)
            .background(
                options.count <= 2 && isFocused
                    ? Color.white.opacity(0.11)
                    : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: 8, hoverOpacity: 0.07))
        .scaleEffect(rowScale)
        .opacity(rowOpacity)
    }
}
