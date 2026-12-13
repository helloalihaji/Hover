import SwiftUI

struct HoverButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 8
    var hoverOpacity: Double = 0.09

    func makeBody(configuration: Configuration) -> some View {
        HoverButtonBody(
            configuration: configuration,
            cornerRadius: cornerRadius,
            hoverOpacity: hoverOpacity
        )
    }
}

private struct HoverButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let cornerRadius: CGFloat
    let hoverOpacity: Double

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.white.opacity(isEnabled && isHovering ? hoverOpacity : 0))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                Color.white.opacity(isEnabled && isHovering ? 0.065 : 0),
                                lineWidth: 0.75
                            )
                    }
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.76 : 1) : 0.5)
            .scaleEffect(reduceMotion ? 1.0 : (configuration.isPressed ? 0.965 : 1.0))
            .animation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion), value: isHovering)
            .animation(
                reduceMotion
                    ? .easeOut(duration: 0.08)
                    : (configuration.isPressed ? .easeOut(duration: 0.075) : MotionCurves.overshoot),
                value: configuration.isPressed
            )
            .onHover { isHovering = $0 }
    }
}

private struct HoverOutlineModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isHovering ? Color.white.opacity(0.22) : Color.clear,
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            }
            .animation(MotionCurves.resolved(MotionCurves.outFast, reduceMotion: reduceMotion), value: isHovering)
            .onHover { isHovering = $0 }
    }
}

extension View {
    func hoverOutline(cornerRadius: CGFloat) -> some View {
        modifier(HoverOutlineModifier(cornerRadius: cornerRadius))
    }
}
