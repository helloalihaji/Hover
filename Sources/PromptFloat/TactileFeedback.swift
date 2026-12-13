import AppKit
import Darwin
import SwiftUI

enum MotionCurves {
    /// Fast, crisp deceleration curve: `cubic-bezier(0.22, 1, 0.36, 1)` (195ms)
    static let out = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.195)

    /// Micro-disclosure & hover curve: `cubic-bezier(0.22, 1, 0.36, 1)` (155ms)
    static let outFast = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.155)

    /// Expressive tactile pop curve: `cubic-bezier(0.34, 1.56, 0.64, 1)` (230ms)
    static let overshoot = Animation.timingCurve(0.34, 1.56, 0.64, 1.0, duration: 0.23)

    /// Smooth row height/opacity collapse: `cubic-bezier(0.22, 1, 0.36, 1)` (215ms)
    static let collapse = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.215)

    /// Interruptible spring for direct manipulation & center-locked wheel slides
    static let interactive = Animation.interactiveSpring(response: 0.21, dampingFraction: 0.84, blendDuration: 0.06)

    static var prefersReducedMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    static func resolved(_ animation: Animation, reduceMotion: Bool = prefersReducedMotion) -> Animation {
        reduceMotion ? .easeOut(duration: 0.12) : animation
    }
}

enum HapticKind: Equatable, Sendable {
    case selection
    case light
    case medium
}

@MainActor
final class HapticsEngine {
    static let shared = HapticsEngine()

    private(set) var recordedEvents: [HapticKind] = []
    private var lastSelectionTime: TimeInterval = 0
    private var lastTapTime: TimeInterval = 0
    private let actuatorBridge = MultitouchActuatorBridge()

    private var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    static func selection() {
        shared.trigger(.selection)
    }

    static func lightTap() {
        shared.trigger(.light)
    }

    static func mediumTap() {
        shared.trigger(.medium)
    }

    func resetRecordedEvents() {
        recordedEvents.removeAll()
        lastSelectionTime = 0
        lastTapTime = 0
    }

    func trigger(_ kind: HapticKind) {
        let now = ProcessInfo.processInfo.systemUptime
        switch kind {
        case .selection:
            guard now - lastSelectionTime >= 0.026 else { return }
            lastSelectionTime = now
        case .light, .medium:
            guard now - lastTapTime >= 0.035 else { return }
            lastTapTime = now
        }

        recordedEvents.append(kind)
        if recordedEvents.count > 64 {
            recordedEvents.removeFirst(recordedEvents.count - 64)
        }

        guard !isRunningTests else { return }

        // Avoid firing haptics on held-down keyboard auto-repeat events.
        if let currentEvent = NSApp.currentEvent,
           currentEvent.type == .keyDown,
           currentEvent.isARepeat {
            return
        }

        let actuated = actuatorBridge.actuate(kind: kind)
        if !actuated {
            let performer = NSHapticFeedbackManager.defaultPerformer
            switch kind {
            case .selection:
                performer.perform(.levelChange, performanceTime: .now)
            case .light:
                performer.perform(.alignment, performanceTime: .now)
            case .medium:
                performer.perform(.generic, performanceTime: .now)
            }
        }
    }
}

private final class MultitouchActuatorBridge {
    private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias GetActuatorFn = @convention(c) (CFTypeRef) -> Unmanaged<CFTypeRef>?
    private typealias IsOpenFn = @convention(c) (CFTypeRef) -> Bool
    private typealias OpenFn = @convention(c) (CFTypeRef) -> Int32
    private typealias ActuateFn = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32

    private var handle: UnsafeMutableRawPointer?
    private var createList: CreateListFn?
    private var getActuator: GetActuatorFn?
    private var isOpen: IsOpenFn?
    private var openActuator: OpenFn?
    private var actuateFn: ActuateFn?
    private var didResolve = false

    private func resolveIfNeeded() {
        guard !didResolve else { return }
        didResolve = true
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let lib = dlopen(path, RTLD_LAZY) else { return }
        handle = lib
        if let sym = dlsym(lib, "MTDeviceCreateList") {
            createList = unsafeBitCast(sym, to: CreateListFn.self)
        }
        if let sym = dlsym(lib, "MTDeviceGetActuator") {
            getActuator = unsafeBitCast(sym, to: GetActuatorFn.self)
        }
        if let sym = dlsym(lib, "MTActuatorIsOpen") {
            isOpen = unsafeBitCast(sym, to: IsOpenFn.self)
        }
        if let sym = dlsym(lib, "MTActuatorOpen") {
            openActuator = unsafeBitCast(sym, to: OpenFn.self)
        }
        if let sym = dlsym(lib, "MTActuatorActuate") {
            actuateFn = unsafeBitCast(sym, to: ActuateFn.self)
        }
    }

    func actuate(kind: HapticKind) -> Bool {
        resolveIfNeeded()
        guard let createList,
              let getActuator,
              let isOpen,
              let openActuator,
              let actuateFn,
              let cfArray = createList()?.takeRetainedValue() else {
            return false
        }

        let count = CFArrayGetCount(cfArray)
        guard count > 0 else { return false }

        let actuationID: Int32
        let intensity: Float
        switch kind {
        case .selection:
            actuationID = 15
            intensity = 0.65
        case .light:
            actuationID = 3
            intensity = 0.85
        case .medium:
            actuationID = 4
            intensity = 1.0
        }

        var didFire = false
        for idx in 0..<count {
            guard let rawPtr = CFArrayGetValueAtIndex(cfArray, idx) else { continue }
            let device = Unmanaged<CFTypeRef>.fromOpaque(rawPtr).takeUnretainedValue()
            guard let actuator = getActuator(device)?.takeUnretainedValue() else { continue }
            if !isOpen(actuator) {
                guard openActuator(actuator) == 0 else { continue }
            }
            if actuateFn(actuator, actuationID, 0, 0.0, intensity) == 0 {
                didFire = true
                break
            }
        }
        return didFire
    }
}

struct WheelStepAccumulator {
    var thresholdPrecise: CGFloat = 18
    var thresholdDiscrete: CGFloat = 0.65
    var cooldown: TimeInterval = 0.105

    private(set) var accumulated: CGFloat = 0
    private var lastStepTime: TimeInterval = -10
    private var lastEventTime: TimeInterval = -10

    mutating func consume(
        deltaY: CGFloat,
        isPrecise: Bool,
        isEnded: Bool = false,
        timestamp: TimeInterval
    ) -> Int {
        if isEnded {
            accumulated = 0
            return 0
        }
        if timestamp - lastEventTime > 0.24 {
            accumulated = 0
        }
        lastEventTime = timestamp
        guard abs(deltaY) > 0.001 else { return 0 }

        // Reset leftover accumulation when reversing scroll direction for instant bidirectional response
        if (deltaY > 0 && accumulated < 0) || (deltaY < 0 && accumulated > 0) {
            accumulated = 0
        }

        accumulated += deltaY
        let threshold = isPrecise ? thresholdPrecise : thresholdDiscrete
        guard abs(accumulated) >= threshold else { return 0 }
        guard timestamp - lastStepTime >= cooldown else {
            accumulated = max(-threshold * 0.65, min(threshold * 0.65, accumulated))
            return 0
        }

        // Natural trackpad scroll downward (negative deltaY) advances to next item (+1)
        let step = accumulated < 0 ? 1 : -1
        accumulated = 0
        lastStepTime = timestamp
        return step
    }

    mutating func reset() {
        accumulated = 0
    }
}

struct ScrollWheelCatcher: NSViewRepresentable {
    var thresholdPrecise: CGFloat = 18
    var cooldown: TimeInterval = 0.105
    let onStep: (Int) -> Void

    func makeNSView(context: Context) -> ScrollWheelMonitorNSView {
        let view = ScrollWheelMonitorNSView()
        view.configure(thresholdPrecise: thresholdPrecise, cooldown: cooldown, onStep: onStep)
        return view
    }

    func updateNSView(_ nsView: ScrollWheelMonitorNSView, context: Context) {
        nsView.configure(thresholdPrecise: thresholdPrecise, cooldown: cooldown, onStep: onStep)
    }
}

final class ScrollWheelMonitorNSView: NSView {
    private var accumulator = WheelStepAccumulator()
    private var onStep: ((Int) -> Void)?
    private var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func configure(
        thresholdPrecise: CGFloat,
        cooldown: TimeInterval,
        onStep: @escaping (Int) -> Void
    ) {
        accumulator.thresholdPrecise = thresholdPrecise
        accumulator.cooldown = cooldown
        self.onStep = onStep
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            installMonitorIfNeeded()
        } else {
            removeMonitor()
        }
    }

    private func installMonitorIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self,
                  let window = self.window,
                  event.window === window,
                  !self.isHiddenOrHasHiddenAncestor else {
                return event
            }
            let localPoint = self.convert(event.locationInWindow, from: nil)
            guard self.bounds.contains(localPoint) else { return event }

            let isEnded = event.phase == .ended || event.phase == .cancelled || event.momentumPhase == .ended
            if event.momentumPhase != [] && event.momentumPhase != .began {
                // Ignore tail momentum so center-locked wheel steps stay deliberate and crisp
                return nil
            }
            let step = self.accumulator.consume(
                deltaY: event.scrollingDeltaY,
                isPrecise: event.hasPreciseScrollingDeltas,
                isEnded: isEnded,
                timestamp: event.timestamp
            )
            if step != 0 {
                MainActor.assumeIsolated {
                    HapticsEngine.selection()
                    self.onStep?(step)
                }
            }
            return nil
        }
    }

    private func removeMonitor() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        accumulator.reset()
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}
