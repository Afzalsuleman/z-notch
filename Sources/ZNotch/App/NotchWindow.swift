import AppKit
import Combine
import ZNotchCore
import SwiftUI

final class NotchPanel: NSPanel {
    var onEscape: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onEscape() }
    // AppKit would otherwise push the window below the menu bar.
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}
final class ClickHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Buttons work without taking the keyboard from the app you are in. Text fields still ask for it themselves.
    override var needsPanelToBecomeKey: Bool { false }
}

/// Accepts files dragged onto the notch.
final class DropContainer: NSView {
    var entered: () -> Void = {}, dropped: ([URL]) -> Void = { _ in }, enabled: () -> Bool = { true }
    override init(frame: NSRect) { super.init(frame: frame); registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { nil }
    private func urls(_ s: NSDraggingInfo) -> [URL] { s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
    private func op(_ s: NSDraggingInfo) -> NSDragOperation { enabled() && s.draggingSource == nil ? .copy : [] }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { let o = op(s); if o != [] { entered() }; return o }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { op(s) }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool { let u = urls(s); guard !u.isEmpty else { return false }; dropped(u); return true }
}

@MainActor final class NotchController {
    /// The open panel's size. Each screen has its own height, the same in every theme.
    static func open(_ m: Model) -> CGSize {
        let height: CGFloat
        if m.panel.showSettings { height = 570 } else {
            switch m.panel.tool {
            case .home: height = 434 + 28 * CGFloat(min(5, max(1, m.todos.open.count)))
            case .timers: height = 540; case .stats: height = 512; case .weather: height = 498; case .usage: height = 488
            case .screen: height = 450; case .calendar: height = 440; default: height = 434
            }
        }
        return CGSize(width: max(680, m.panel.notch.width + 470), height: height + (m.settings.p.tall ? 90 : 0))
    }
    private let model: Model, window: NotchPanel
    private var monitors: [Any] = [], bag = Set<AnyCancellable>(), pending: DispatchWorkItem?, shrink: DispatchWorkItem?, wantsOpen: Bool?
    private var watch: Timer?, lastApp: NSRunningApplication?
    /// Opened from the keyboard or the menu, the panel waits for the pointer to come in before leaving can close it.
    private var visited = true
    private var state: PanelState { model.panel }

    init(_ model: Model) {
        self.model = model
        window = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
        window.isMovable = false; window.hidesOnDeactivate = false; window.becomesKeyOnlyIfNeeded = true; window.isReleasedWhenClosed = false
        window.appearance = model.settings.appearance
        window.onEscape = { [weak self] in self?.close() }

        let box = DropContainer(frame: .zero), host = ClickHost(rootView: RootView().inject(model))
        host.sizingOptions = []; host.autoresizingMask = [.width, .height]; box.addSubview(host)
        box.enabled = { [weak model] in model?.settings.isOn(.files) == true }
        box.entered = { [weak self] in self?.model.open(.files); self?.expand() }
        box.dropped = { [weak model] in model?.shelf.add($0) }
        window.contentView = box

        model.takeKeyboard = { [weak self] in self?.window.makeKeyAndOrderFront(nil) }
        model.settings.$p.map { [$0.look.rawValue, $0.theme.rawValue] }.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] _ in self?.window.appearance = self?.model.settings.appearance }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in self?.place() }.store(in: &bag)
        // Anything that widens the closed notch changes the window's size too.
        Publishers.MergeMany(state.$ticker.map { _ in () }.eraseToAnyPublisher(), state.$flag.map { _ in () }.eraseToAnyPublisher(), state.$soon.map { _ in () }.eraseToAnyPublisher(), state.$calls.map { _ in () }.eraseToAnyPublisher(), state.$callOpen.map { _ in () }.eraseToAnyPublisher(), model.timers.$items.map { _ in () }.eraseToAnyPublisher(), model.hud.$level.map { _ in () }.eraseToAnyPublisher())
            .receive(on: RunLoop.main).sink { [weak self] in if self?.state.expanded == false { self?.resize() } }.store(in: &bag)

        // The open panel changes height with the screen it shows.
        Publishers.MergeMany(state.$tool.map { _ in () }.eraseToAnyPublisher(), state.$showSettings.map { _ in () }.eraseToAnyPublisher(), model.settings.$p.map { _ in () }.eraseToAnyPublisher(), model.todos.$items.map { _ in () }.eraseToAnyPublisher())
            .receive(on: RunLoop.main).sink { [weak self] in if self?.state.expanded == true { self?.refit() } }.store(in: &bag)

        // For profiling: the pointer can't change what is being measured.
        if CommandLine.arguments.contains("--no-mouse") { window.ignoresMouseEvents = true; place(); window.orderFrontRegardless(); return }
        let moved: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moved, handler: { [weak self] _ in MainActor.assumeIsolated { self?.track() } }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moved, handler: { [weak self] e in MainActor.assumeIsolated { self?.track() }; return e }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in MainActor.assumeIsolated { guard let s = self, !s.state.pinned, s.state.hold == 0 else { return }; s.close() } }) { monitors.append(m) }
        lastApp = NSWorkspace.shared.frontmostApplication
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification).sink { [weak self] n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a != .current { self?.lastApp = a }
        }.store(in: &bag)
        place(); window.orderFrontRegardless()
    }

    /// The screen with a notch if there is one, otherwise the one with the menu bar.
    private var screen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first }

    private func place() {
        guard let s = screen else { return }
        if s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            state.hasNotch = true; state.notch = CGSize(width: s.frame.width - l.width - r.width, height: s.safeAreaInsets.top)
        } else {
            state.hasNotch = false; state.notch = CGSize(width: 180, height: max(24, s.frame.maxY - s.visibleFrame.maxY))
        }
        resize(); window.orderFrontRegardless()
    }
    private func frame(_ size: CGSize) -> NSRect {
        guard let s = screen else { return .zero }
        return NSRect(x: (s.frame.midX - size.width / 2).rounded(), y: s.frame.maxY - size.height, width: size.width, height: size.height)
    }
    private func resize() {
        shrink?.cancel()
        // During Show Desktop (a click on the wallpaper) macOS animates every change of a window's size, which looked like the notch closing a second time.
        // So the folded window keeps its size, lets clicks through, and shrinks once the windows are back.
        if !state.expanded, window.frame.height > RootView.closedSize(model).height + 1 {
            // Three quiet looks in a row, so the windows have finished sliding back.
            quiet = showingDesktop() ? 0 : quiet + 1
            if waiting ? quiet < 3 : quiet == 0 {
                waiting = true; window.ignoresMouseEvents = !state.announcing // a flag keeps its buttons
                let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.resize() } }
                shrink = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w); return
            }
        }
        settle()
        window.setFrame(frame(state.expanded ? Self.open(model) : RootView.closedSize(model)), display: true)
    }

    private func settle() { quiet = 0; if waiting { waiting = false; window.ignoresMouseEvents = false } }
    private var waiting = false, quiet = 0
    /// The layer macOS puts over the screen while the desktop is revealed. Replaced in tests.
    var showingDesktop: () -> Bool = {
        ((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []).contains { $0[kCGWindowOwnerName as String] as? String == "WindowManager" && $0[kCGWindowLayer as String] as? Int == 18 }
    }

    /// Grows at once and shrinks after the animation, so nothing is cut off on the way.
    private func refit() {
        let target = Self.open(model), now = window.frame.size
        guard target != now else { shrink?.cancel(); return }
        shrink?.cancel()
        window.setFrame(frame(CGSize(width: max(target.width, now.width), height: max(target.height, now.height))), display: false)
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { guard let self, self.state.expanded else { return }; self.window.setFrame(self.frame(Self.open(self.model)), display: true) } }
        shrink = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: w)
    }

    func track(at: NSPoint = NSEvent.mouseLocation, pressed: Bool = NSEvent.pressedMouseButtons != 0) {
        let area = frame(state.expanded ? Self.open(model) : RootView.closedSize(model))
        // The very top row of pixels counts as inside, so throwing the pointer at the screen edge works.
        let inside = area.insetBy(dx: state.expanded ? -14 : 0, dy: state.expanded ? -14 : -2).contains(at) || (state.expanded && window.childWindows?.contains { $0.isVisible && $0.frame.insetBy(dx: -14, dy: -14).contains(at) } == true)
        if state.expanded {
            if inside { visited = true } else if !visited { return }
            if inside || state.pinned || state.hold > 0 || pressed { later(nil); return }
            later(false, after: window.isKeyWindow ? 1.2 : 0.35)
        } else if inside, !state.announcing, // a flag has its own buttons; opening the panel would cover them
                  model.settings.p.openOnHover, !pressed { later(true, after: 0.12) } else { later(nil) }
    }
    private func later(_ open: Bool?, after: TimeInterval = 0) {
        if open == wantsOpen { return }
        pending?.cancel(); wantsOpen = open
        guard let open else { return }
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.wantsOpen = nil; open ? self?.expand() : self?.close() } }
        pending = w; DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: w)
    }

    func expand(focus: Bool = false) {
        later(nil)
        if focus { window.makeKeyAndOrderFront(nil) }
        guard !state.expanded else { return }
        visited = !focus; shrink?.cancel(); settle()
        window.setFrame(frame(Self.open(model)), display: false)
        withAnimation(Self.motion) { state.expanded = true }
        // While Z Notch has the keyboard, macOS does not tell it about the pointer elsewhere, so it looks for itself. Pauses while a menu is open.
        watch?.invalidate()
        let t = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        watch = t; RunLoop.main.add(t, forMode: .default)
    }
    func close() {
        later(nil)
        guard state.expanded else { return }
        state.pinned = false; watch?.invalidate(); watch = nil
        releaseKeyboard()
        withAnimation(Self.motion) { state.expanded = false }
        // Shrink the window once the panel has folded away, so it stops covering what is underneath.
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { guard let self, !self.state.expanded else { return }; self.resize() } }
        shrink = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }
    /// Hands typing back to the app you were in. The window stays where it is: hiding it for a moment looked like closing twice.
    private func releaseKeyboard() {
        guard window.isKeyWindow || NSApp.isActive else { return }
        window.makeFirstResponder(nil)
        let front = NSWorkspace.shared.frontmostApplication == .current
        NSApp.deactivate()
        // A file picker brings Z Notch itself to the front; then the app from before gets its place back.
        if front, let a = lastApp, !a.isTerminated { a.activate() }
    }
    /// Where the pointer is. Replaced in tests.
    var pointer: () -> NSPoint? = { NSEvent.mouseLocation }
    private func look() { if let p = pointer(), !CommandLine.arguments.contains("--no-mouse") { track(at: p) } }
    var windowFrame: NSRect { window.frame }
    var screenFrame: NSRect { screen?.frame ?? .zero }
    func toggle() { state.expanded ? close() : expand(focus: true) }
    private static var motion: Animation { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .linear(duration: 0.1) : .spring(response: 0.34, dampingFraction: 0.86) }
}
