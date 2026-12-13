import AppKit
import Carbon.HIToolbox
import SwiftUI

enum ResizeZone: Equatable {
    case top
    case bottom
    case left
    case right
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    static func detect(
        at point: NSPoint,
        in bounds: NSRect,
        edgeInset: CGFloat = 6,
        cornerSize: CGFloat = 18
    ) -> ResizeZone? {
        guard bounds.width > cornerSize * 2, bounds.height > cornerSize * 2 else { return nil }
        guard bounds.insetBy(dx: -edgeInset, dy: -edgeInset).contains(point) else { return nil }

        let nearLeft = point.x <= bounds.minX + cornerSize
        let nearRight = point.x >= bounds.maxX - cornerSize
        let nearBottom = point.y <= bounds.minY + cornerSize
        let nearTop = point.y >= bounds.maxY - cornerSize

        let onLeftEdge = point.x <= bounds.minX + edgeInset
        let onRightEdge = point.x >= bounds.maxX - edgeInset
        let onBottomEdge = point.y <= bounds.minY + edgeInset
        let onTopEdge = point.y >= bounds.maxY - edgeInset

        if (onLeftEdge && nearTop) || (onTopEdge && nearLeft) { return .topLeft }
        if (onRightEdge && nearTop) || (onTopEdge && nearRight) { return .topRight }
        if (onLeftEdge && nearBottom) || (onBottomEdge && nearLeft) { return .bottomLeft }
        if (onRightEdge && nearBottom) || (onBottomEdge && nearRight) { return .bottomRight }

        if onTopEdge { return .top }
        if onBottomEdge { return .bottom }
        if onLeftEdge { return .left }
        if onRightEdge { return .right }
        return nil
    }

    var cursor: NSCursor {
        switch self {
        case .left, .right:
            return .resizeLeftRight
        case .top, .bottom:
            return .resizeUpDown
        case .topLeft, .bottomRight, .topRight, .bottomLeft:
            return .crosshair
        }
    }

    func resizedFrame(
        from initial: NSRect,
        deltaX: CGFloat,
        deltaY: CGFloat,
        minSize: NSSize,
        visibleFrame: NSRect?
    ) -> NSRect {
        var frame = initial

        switch self {
        case .right, .topRight, .bottomRight:
            let newWidth = max(minSize.width, initial.width + deltaX)
            frame.size.width = newWidth
        case .left, .topLeft, .bottomLeft:
            let maxX = initial.maxX
            let proposedWidth = max(minSize.width, initial.width - deltaX)
            frame.origin.x = maxX - proposedWidth
            frame.size.width = proposedWidth
        case .top, .bottom:
            break
        }

        switch self {
        case .top, .topLeft, .topRight:
            let newHeight = max(minSize.height, initial.height + deltaY)
            frame.size.height = newHeight
        case .bottom, .bottomLeft, .bottomRight:
            let maxY = initial.maxY
            let proposedHeight = max(minSize.height, initial.height - deltaY)
            frame.origin.y = maxY - proposedHeight
            frame.size.height = proposedHeight
        case .left, .right:
            break
        }

        if let visibleFrame {
            frame.size.width = min(frame.size.width, visibleFrame.width)
            frame.size.height = min(frame.size.height, visibleFrame.height)
            if frame.maxY > visibleFrame.maxY {
                if self == .top || self == .topLeft || self == .topRight {
                    frame.size.height = max(minSize.height, visibleFrame.maxY - frame.origin.y)
                } else {
                    frame.origin.y = visibleFrame.maxY - frame.size.height
                }
            }
        }

        return frame
    }
}

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    var isResizablePanel: Bool = true
    private var activeResizeZone: ResizeZone?
    private var resizeStartMouseLocation: NSPoint = .zero
    private var resizeStartFrame: NSRect = .zero
    var onFrameChanged: (() -> Void)?
    var onHeaderDoubleClick: (() -> Void)?
    var onEdgeDoubleClick: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        let windowBounds = NSRect(origin: .zero, size: frame.size)
        let windowPoint = event.locationInWindow

        switch event.type {
        case .mouseMoved:
            if isResizablePanel, let zone = ResizeZone.detect(at: windowPoint, in: windowBounds) {
                zone.cursor.set()
            } else {
                NSCursor.arrow.set()
            }
            super.sendEvent(event)

        case .leftMouseDown:
            if isResizablePanel, let zone = ResizeZone.detect(at: windowPoint, in: windowBounds) {
                if event.clickCount >= 2 {
                    activeResizeZone = nil
                    NSCursor.arrow.set()
                    if let onEdgeDoubleClick {
                        onEdgeDoubleClick()
                    } else {
                        onHeaderDoubleClick?()
                    }
                    return
                }
                activeResizeZone = zone
                resizeStartMouseLocation = NSEvent.mouseLocation
                resizeStartFrame = frame
                zone.cursor.set()
                return
            }
            if !NSApp.isActive || !isKeyWindow {
                NSApp.activate(ignoringOtherApps: true)
                makeKey()
            }
            super.sendEvent(event)

        case .leftMouseDragged:
            if let zone = activeResizeZone {
                let currentMouse = NSEvent.mouseLocation
                let deltaX = currentMouse.x - resizeStartMouseLocation.x
                let deltaY = currentMouse.y - resizeStartMouseLocation.y
                let visibleFrame = (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
                let newFrame = zone.resizedFrame(
                    from: resizeStartFrame,
                    deltaX: deltaX,
                    deltaY: deltaY,
                    minSize: minSize,
                    visibleFrame: visibleFrame
                )
                setFrame(newFrame, display: true)
                zone.cursor.set()
                onFrameChanged?()
                return
            }
            super.sendEvent(event)

        case .leftMouseUp:
            if activeResizeZone != nil {
                activeResizeZone = nil
                NSCursor.arrow.set()
                onFrameChanged?()
                return
            }
            super.sendEvent(event)

        default:
            super.sendEvent(event)
        }
    }
}

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    enum WindowDefaults {
        static let width = "mainWindowWidth"
        static let height = "mainWindowHeight"
        static let originX = "mainWindowOriginX"
        static let originY = "mainWindowOriginY"
        static let defaultWidth: CGFloat = 520
        static let defaultHeight: CGFloat = 310
        static let minWidth: CGFloat = 380
        static let minHeight: CGFloat = 220
    }

    private let state = AppState()
    private var panel: FloatingPanel!
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem!
    private var globalHotKey: GlobalHotKey?
    private var newConversationHotKey: GlobalHotKey?
    private var localMonitor: Any?
    private var didCompleteInitialLaunch = false

    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard activateExistingCopyIfNeeded() else { return }
        createMainMenu()
        NSApp.setActivationPolicy(.accessory)
        createPanel()
        createStatusItem()
        installInputHandlers()
        showPanel()
        didCompleteInitialLaunch = true
        if CommandLine.arguments.contains("--open-settings") {
            showSettings()
        }
    }

    private func activateExistingCopyIfNeeded() -> Bool {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier else { return true }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        guard let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .first(where: { $0.processIdentifier != currentPID && !$0.isTerminated }) else {
            return true
        }

        existing.activate(options: .activateAllWindows)
        NSApp.terminate(nil)
        return false
    }

    private func createMainMenu() {
        let mainMenu = NSMenu(title: "Main Menu")

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Hover")
        appMenu.addItem(
            withTitle: "About Hover",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        let settingsItem = appMenu.addItem(
            withTitle: "Settings…",
            action: #selector(showSettingsFromMenu),
            keyEquivalent: ","
        )
        settingsItem.target = self
        let newConversationItem = appMenu.addItem(
            withTitle: "New Conversation",
            action: #selector(newPrompt),
            keyEquivalent: "n"
        )
        newConversationItem.target = self
        newConversationItem.keyEquivalentModifierMask = .control
        let resetWindowItem = appMenu.addItem(
            withTitle: "Reset Window Size & Position",
            action: #selector(resetPanelFrame),
            keyEquivalent: "0"
        )
        resetWindowItem.target = self
        resetWindowItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Quit Hover",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
    }

    private func createPanel() {
        let savedWidth = UserDefaults.standard.double(forKey: WindowDefaults.width)
        let savedHeight = UserDefaults.standard.double(forKey: WindowDefaults.height)
        let maxInitialHeight = ((NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.height ?? 900) - 80
        let size = NSSize(
            width: savedWidth >= WindowDefaults.minWidth ? savedWidth : WindowDefaults.defaultWidth,
            height: savedHeight >= WindowDefaults.minHeight
                ? min(savedHeight, maxInitialHeight)
                : WindowDefaults.defaultHeight
        )
        panel = FloatingPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .fullSizeContentView, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.acceptsMouseMovedEvents = true
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.titlebarSeparatorStyle = .none
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.standardWindowButton(.closeButton)?.superview?.superview?.isHidden = true
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.animationBehavior = .utilityWindow
        panel.minSize = NSSize(width: WindowDefaults.minWidth, height: WindowDefaults.minHeight)
        panel.delegate = self
        panel.onFrameChanged = { [weak self] in
            self?.persistPanelFrame()
        }
        panel.onHeaderDoubleClick = { [weak self] in
            self?.resetPanelSizeToDefault()
        }
        panel.onEdgeDoubleClick = { [weak self] in
            self?.resetPanelSizeToDefault()
        }

        let root = ComposerView(
            state: state,
            openSettings: { [weak self] in self?.showSettings() },
            resetWindowFrame: { [weak self] in self?.resetPanelSizeToDefault() },
            closePanel: { [weak self] in
                guard let self else { return }
                if self.panel.isVisible {
                    CuelumeEngine.shared.play(.close, options: CuelumePlayOptions(emphasis: .subtle))
                }
                self.panel.orderOut(nil)
            }
        )
        let hostingView = NSHostingView(rootView: root)
        hostingView.sizingOptions = []
        hostingView.safeAreaRegions = []
        panel.contentView = hostingView
        restoreOrPositionPanel()
    }

    private func createStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "sparkles.rectangle.stack", accessibilityDescription: "Hover")

        let menu = NSMenu()
        let showItem = menu.addItem(withTitle: "Show Hover", action: #selector(togglePanel), keyEquivalent: "")
        showItem.target = self
        let newItem = menu.addItem(withTitle: "New Conversation", action: #selector(newPrompt), keyEquivalent: "n")
        newItem.target = self
        newItem.keyEquivalentModifierMask = .control
        let resetItem = menu.addItem(withTitle: "Reset Window Size & Position", action: #selector(resetPanelFrame), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(.separator())
        let settingsItem = menu.addItem(withTitle: "Settings…", action: #selector(showSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Hover", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    private func installInputHandlers() {
        globalHotKey = GlobalHotKey { [weak self] in
            self?.togglePanel()
        }
        newConversationHotKey = GlobalHotKey(
            keyCode: UInt32(kVK_ANSI_N),
            modifiers: UInt32(controlKey),
            identifier: 2
        ) { [weak self] in
            self?.newPrompt()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if self.handle(event: event) { return nil }
            return event
        }
    }

    @discardableResult
    private func handle(event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let shortcutFlags = flags.intersection([.command, .control, .option, .shift])
        let isNewConversation = (event.charactersIgnoringModifiers?.lowercased() == "n" || event.keyCode == UInt16(kVK_ANSI_N))
            && shortcutFlags == .control
        if isNewConversation {
            newPrompt()
            return true
        }

        let isPaste = (event.charactersIgnoringModifiers?.lowercased() == "v" || event.keyCode == UInt16(kVK_ANSI_V))
            && shortcutFlags == .command
        if isPaste {
            if panel.isKeyWindow {
                if let textView = panel.firstResponder as? ComposerNSTextView {
                    textView.paste(nil)
                    return true
                }
                if let data = imageData(from: .general) {
                    NotificationCenter.default.post(name: .promptFloatPastedImage, object: data)
                    return true
                }
                if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
                    state.input += text
                    NotificationCenter.default.post(name: .promptFloatFocusInput, object: nil)
                    return true
                }
            }
            if NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self) {
                return true
            }
        }
        return false
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            CuelumeEngine.shared.play(.close, options: CuelumePlayOptions(emphasis: .subtle))
            panel.orderOut(nil)
        } else {
            showPanel()
        }
    }

    @objc private func newPrompt() {
        CuelumeEngine.shared.play(.tap, options: CuelumePlayOptions(emphasis: .subtle, input: .keyboard))
        state.clearConversation()
        showPanel()
        NotificationCenter.default.post(name: .promptFloatFocusInput, object: nil)
    }

    private func showPanel() {
        let wasVisible = panel.isVisible
        NSApp.activate(ignoringOtherApps: true)
        if !wasVisible {
            restoreOrPositionPanel()
        } else {
            clampPanelToVisibleScreen()
        }
        panel.makeKeyAndOrderFront(nil)
        if didCompleteInitialLaunch && !wasVisible {
            CuelumeEngine.shared.play(.open, options: CuelumePlayOptions(emphasis: .subtle))
        }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .promptFloatFocusInput, object: nil)
        }
    }

    @objc private func resetPanelSizeToDefault() {
        let current = panel.frame
        let defaultWidth = WindowDefaults.defaultWidth
        let defaultHeight = WindowDefaults.defaultHeight

        var target = NSRect(
            x: round(current.midX - defaultWidth / 2),
            y: round(current.midY - defaultHeight / 2),
            width: defaultWidth,
            height: defaultHeight
        )

        if let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            target.size.width = min(max(target.size.width, WindowDefaults.minWidth), visible.width - 24)
            target.size.height = min(max(target.size.height, WindowDefaults.minHeight), visible.height - 24)
            target.origin.x = min(max(target.origin.x, visible.minX + 12), visible.maxX - target.width - 12)
            target.origin.y = min(max(target.origin.y, visible.minY + 12), visible.maxY - target.height - 12)
        }

        panel.setFrame(target, display: true, animate: true)
        persistPanelFrame()
    }

    @objc private func resetPanelFrame() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: WindowDefaults.width)
        defaults.removeObject(forKey: WindowDefaults.height)
        defaults.removeObject(forKey: WindowDefaults.originX)
        defaults.removeObject(forKey: WindowDefaults.originY)

        let defaultSize = NSSize(width: WindowDefaults.defaultWidth, height: WindowDefaults.defaultHeight)
        if let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let width = min(max(defaultSize.width, WindowDefaults.minWidth), visible.width - 24)
            let height = min(max(defaultSize.height, WindowDefaults.minHeight), visible.height - 40)
            let origin = NSPoint(
                x: visible.midX - width / 2,
                y: max(visible.minY + 20, min(visible.maxY - height - 20, visible.minY + 120))
            )
            panel.setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: true, animate: true)
        } else {
            panel.setFrame(NSRect(origin: panel.frame.origin, size: defaultSize), display: true, animate: true)
            panel.center()
        }
        persistPanelFrame()
    }

    private func restoreOrPositionPanel() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: WindowDefaults.originX) != nil,
           defaults.object(forKey: WindowDefaults.originY) != nil {
            let x = defaults.double(forKey: WindowDefaults.originX)
            let y = defaults.double(forKey: WindowDefaults.originY)
            panel.setFrameOrigin(NSPoint(x: x, y: y))
            clampPanelToVisibleScreen()
        } else {
            positionPanelNearBottom()
        }
    }

    private func clampPanelToVisibleScreen() {
        guard let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        var frame = panel.frame
        frame.size.width = min(max(frame.size.width, WindowDefaults.minWidth), visible.width - 24)
        frame.size.height = min(max(frame.size.height, WindowDefaults.minHeight), visible.height - 24)
        frame.origin.x = min(max(frame.origin.x, visible.minX + 12), visible.maxX - frame.width - 12)
        frame.origin.y = min(max(frame.origin.y, visible.minY + 12), visible.maxY - frame.height - 12)
        if frame != panel.frame {
            panel.setFrame(frame, display: true)
        }
    }

    private func positionPanelNearBottom() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            panel.center()
            return
        }
        let visible = screen.visibleFrame
        var frame = panel.frame
        frame.size.width = min(max(frame.size.width, WindowDefaults.minWidth), visible.width - 24)
        frame.size.height = min(max(frame.size.height, WindowDefaults.minHeight), visible.height - 40)
        let origin = NSPoint(
            x: visible.midX - frame.width / 2,
            y: max(visible.minY + 20, min(visible.maxY - frame.height - 20, visible.minY + 120))
        )
        frame.origin = origin
        panel.setFrame(frame, display: true)
    }

    private func persistPanelFrame() {
        guard panel != nil else { return }
        let frame = panel.frame
        UserDefaults.standard.set(frame.width, forKey: WindowDefaults.width)
        UserDefaults.standard.set(frame.height, forKey: WindowDefaults.height)
        UserDefaults.standard.set(frame.origin.x, forKey: WindowDefaults.originX)
        UserDefaults.standard.set(frame.origin.y, forKey: WindowDefaults.originY)
    }

    func windowDidResize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === panel else { return }
        persistPanelFrame()
    }

    func windowDidMove(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === panel else { return }
        persistPanelFrame()
    }

    @objc private func showSettingsFromMenu() {
        showSettings()
    }

    private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 760, height: 550),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Hover Settings"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(state: state))
            if !window.setFrameUsingName("HoverSettingsWindow") {
                window.center()
            }
            window.setFrameAutosaveName("HoverSettingsWindow")
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
