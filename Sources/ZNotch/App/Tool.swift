import SwiftUI

enum Tool: String, CaseIterable, Codable, Identifiable {
    case home, tasks, timers, calendar, weather, stats, screen, clipboard, files, notes, emoji, message, sounds, usage
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"; case .tasks: "To-dos"; case .timers: "Timers"; case .calendar: "Calendar"; case .weather: "Weather"
        case .stats: "This Mac"; case .screen: "Screen time"; case .clipboard: "Clipboard"; case .files: "Files"; case .notes: "Notes"
        case .emoji: "Emoji"; case .message: "Ticker"; case .sounds: "Sounds"; case .usage: "AI usage"
        }
    }
    var symbol: String {
        switch self {
        case .home: "house"; case .tasks: "checklist"; case .timers: "timer"; case .calendar: "calendar"; case .weather: "cloud.sun"
        case .stats: "gauge.with.dots.needle.50percent"; case .screen: "hourglass"; case .clipboard: "doc.on.clipboard"; case .files: "tray.full"
        case .notes: "note.text"; case .emoji: "face.smiling"; case .message: "textformat.abc.dottedunderline"
        case .sounds: "headphones"; case .usage: "sparkles"
        }
    }
    /// A few tools wear something from the world of the theme.
    func symbol(in t: Theme) -> String {
        let own: [Tool: String] = switch t {
        case .dock: [:]
        case .iron: [.home: "bolt.fill", .stats: "cpu.fill", .files: "tray.full.fill"]
        case .film: [.home: "play.rectangle.fill"]
        case .potter: [.home: "house.lodge.fill", .notes: "scroll.fill", .usage: "wand.and.stars", .files: "suitcase.fill", .weather: "cloud.moon.fill", .clipboard: "book.closed.fill", .message: "envelope.fill", .timers: "hourglass", .screen: "eye.fill"]
        case .doom: [.home: "crown.fill", .stats: "bolt.fill", .usage: "sparkles", .notes: "scroll.fill", .weather: "cloud.bolt.fill", .files: "shield.fill"]
        }
        return own[self] ?? symbol
    }
    /// Each tool's colour on the branch.
    var tint: Color {
        switch self {
        case .home, .message: Ink.lamp(0xF6B545); case .tasks, .stats: Ink.lamp(0x7FD6A0); case .timers, .screen: Ink.lamp(0xFF8D74)
        case .calendar, .files: Ink.lamp(0x7DBBF5); case .weather, .notes: Ink.lamp(0xFFD977); case .clipboard, .usage: Ink.lamp(0xC3A4F4)
        case .emoji: Ink.lamp(0xFFA9C4); case .sounds: Ink.lamp(0x72D8D4)
        }
    }
    var blurb: String {
        switch self {
        case .home: "Today at a glance"; case .tasks: "Tasks with focus sessions"; case .timers: "Countdowns, stopwatches, reminders"
        case .calendar: "Events and meeting alerts"; case .weather: "Now, hourly, 10 days"; case .stats: "CPU, memory, disk, battery"
        case .screen: "Where your time goes"; case .clipboard: "Everything you copied"; case .files: "Shelf and converter"
        case .notes: "Quick notes"; case .emoji: "Find and copy emoji"
        case .message: "LED text under the notch"; case .sounds: "Ambient sound mixer"; case .usage: "What's left of your plans"
        }
    }
}
