import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: Model!, notch: NotchController!, item: NSStatusItem!, hotKey: EventHotKeyRef?, bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ n: Notification) {
        model = Model(); _ = model.clipboard; _ = model.screenTime
        model.weather.mayAsk = true
        model.meetings.start(); model.agents.start(); model.plans.refresh(); model.music.start()
        notch = NotchController(model); model.hud.start()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = ZeeMark.plain
        // The menu bar and the app's own icon follow the theme.
        model.settings.$p.map(\.theme).removeDuplicates().sink { [weak self] t in Painter.shared.prepare(t) { self?.dress(t) }; if t == .dock { self?.dress(t) } }.store(in: &bag)
        for t in [Theme.iron, .film] { Film.of(t).$version.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in if self?.model.settings.p.theme == t { self?.dress(t) } }.store(in: &bag) }
        let menu = NSMenu()
        for (title, action, key) in [("Open Z Notch   ⌃⌥P", #selector(openPanel), ""), ("Settings…", #selector(openSettings), ",")] {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key); i.target = self; menu.addItem(i)
        }
        menu.addItem(.separator()); menu.addItem(NSMenuItem(title: "Quit Z Notch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        registerHotKey()
        let args = CommandLine.arguments // --open <tool> starts on one screen, for profiling
        if let i = args.firstIndex(of: "--open"), args.count > i + 1, let t = Tool(rawValue: args[i + 1]) { model.open(t); model.panel.pinned = true; notch.expand() }
        else if !model.settings.p.welcomed { model.panel.showSettings = true; model.panel.pinned = true; notch.expand() }
    }
    private func dress(_ t: Theme) {
        guard t == model.settings.p.theme || t == .dock else { return }
        item.button?.image = Painter.shared.icon(t, size: 18) ?? ZeeMark.plain
        item.button?.image?.accessibilityDescription = "Z Notch"
        NSApp.applicationIconImage = Painter.shared.icon(t, size: 512, margin: 0.1) // nil brings the app's own icon back
    }
    func applicationWillTerminate(_ n: Notification) { model.screenTime.save() }
    @objc private func openPanel() { notch.expand(focus: true) }
    @objc private func openSettings() { model.panel.showSettings = true; notch.expand(focus: true) }

    /// ⌃⌥P through Carbon, which needs no Accessibility permission.
    private func registerHotKey() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
            let d = Unmanaged<AppDelegate>.fromOpaque(me!).takeUnretainedValue()
            MainActor.assumeIsolated { d.notch.toggle() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_P), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x50455243, id: 1), GetApplicationEventTarget(), 0, &hotKey)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared, args = CommandLine.arguments
    if let i = args.firstIndex(of: "--snapshots"), args.count > i + 1 { app.setActivationPolicy(.prohibited); Snapshots.run(to: URL(fileURLWithPath: args[i + 1]), dark: !args.contains("--light"), theme: Theme.allCases.first { args.contains("--" + $0.rawValue.lowercased()) } ?? .dock); exit(0) }
    if let i = args.firstIndex(of: "--icon"), args.count > i + 1 { Snapshots.icon(to: URL(fileURLWithPath: args[i + 1])); exit(0) }
    if args.contains("--usage") { SelfTest.usage(); exit(0) }
    if let i = args.firstIndex(of: "--record"), args.count > i + 2 { app.setActivationPolicy(.accessory); Recorder.run(to: URL(fileURLWithPath: args[i + 1]), wallpaper: URL(fileURLWithPath: args[i + 2]), only: Array(args.dropFirst(i + 3))); exit(0) }
    if args.contains("--perf") { app.setActivationPolicy(.accessory); Perf.run(); exit(0) }
    if args.contains("--player") { SelfTest.player(); exit(0) }
    if args.contains("--agents") { SelfTest.agents(); exit(0) }
    if args.contains("--plans") { SelfTest.plans(); exit(0) }
    if args.contains("--selftest") { app.setActivationPolicy(.accessory); exit(SelfTest.run() ? 0 : 1) }
    let delegate = AppDelegate()
    app.delegate = delegate; app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
