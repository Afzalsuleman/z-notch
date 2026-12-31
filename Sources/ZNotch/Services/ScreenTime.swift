import AppKit
import ZNotchCore

/// Counts the frontmost app while you are active. macOS keeps its own Screen Time data private,
/// so history starts the day Z Notch is installed.
@MainActor final class ScreenTime: ObservableObject {
    @Published var log: ScreenLog
    private var tick: Timer?, last = Date(), unsaved = 0.0
    private let settings: Settings

    init(_ settings: Settings) {
        self.settings = settings
        log = Disk.load("screen-time", ScreenLog())
        tick = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.count() } }
        tick?.tolerance = 1
    }
    private func count() {
        let now = Date(), step = now.timeIntervalSince(last)
        last = now
        // A long gap means the Mac slept; two minutes without input means nobody is there.
        guard !Demo.on, settings.isOn(.screen), step < 20, let any = CGEventType(rawValue: ~0),
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any) < 120,
              let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier, id != "com.apple.loginwindow" else { return }
        let uti = log.apps[id]?.category ?? ScreenLog.category(fromUTI: app.bundleURL.flatMap { Bundle(url: $0) }?.infoDictionary?["LSApplicationCategoryType"] as? String)
        log.add(step, bundle: id, app: .init(name: app.localizedName ?? id, category: uti), at: now)
        unsaved += step
        if unsaved >= 60 { save() }
    }
    func save() { unsaved = 0; log.prune(keeping: 62, now: Date()); Disk.save("screen-time", log) }
}
