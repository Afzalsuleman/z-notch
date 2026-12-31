import ZNotchCore
import SwiftUI

/// Asks for calendar access first, then shows the accounts and alerts.
struct CalendarAccess: View {
    @EnvironmentObject var store: CalendarStore
    @EnvironmentObject var panel: PanelState
    var body: some View {
        if store.events { CalendarSetup { panel.calendarSetup = false } } else {
            Empty(symbol: "calendar", title: store.denied ? "Calendar access is off" : "Connect your calendar",
                  detail: store.denied ? "Turn on full access for Z Notch in System Settings › Privacy & Security › Calendars." : "Allow access first. Then add your Google and Microsoft accounts; they show side by side.",
                  button: (store.denied ? "Open System Settings" : "Connect", {
                    if store.denied { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!) } else { Task { await store.connect() } }
                  }))
        }
    }
}

/// Which calendars show, how to add more, and when to be told about meetings.
struct CalendarSetup: View {
    let done: () -> Void
    @EnvironmentObject var store: CalendarStore
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var meetings: Meetings
    var body: some View {
        HStack(spacing: 10) {
            Tile {
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text("Calendars").h1(); Spacer(); Button("Add Google or Microsoft") { CalendarStore.openAccounts() }.buttonStyle(Pill(on: true)) }
                    Text("Choose Google, or Microsoft Exchange for Outlook and Microsoft 365. Sign in, leave Calendars on, and repeat for each account.").small().fixedSize(horizontal: false, vertical: true)
                    Scroller {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(store.accounts) { a in
                                Text(a.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.soft).padding(.top, 5)
                                ForEach(a.calendars) { c in
                                    let on = !settings.p.hiddenCalendars.contains(c.id)
                                    Button { store.toggle(c.id) } label: { HStack(spacing: 7) { Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(c.color); Text(c.name).font(.system(size: 12)).foregroundStyle(on ? Ink.text : Ink.soft).lineLimit(1); Spacer() }.contentShape(Rectangle()) }
                                        .buttonStyle(.plain).accessibilityValue(on ? "shown" : "hidden")
                                }
                            }
                        }
                    }
                }
            }
            Tile {
                VStack(alignment: .leading, spacing: 9) {
                    HStack { Text("Meeting alerts").h1(); Spacer(); Button("Done", action: done).buttonStyle(Pill()) }
                    Text("Raise a flag at the notch").small()
                    ForEach([10, 5, 2, 0], id: \.self) { l in
                        Toggle(l == 0 ? "When it starts" : "\(l) minutes before", isOn: Binding(get: { settings.p.meetingLeads.contains(l) }, set: { if $0 { settings.p.meetingLeads.insert(l) } else { settings.p.meetingLeads.remove(l) } }))
                    }
                    Divider()
                    Toggle("Play a chirp", isOn: $settings.p.meetingSound)
                    Toggle("Say it out loud, 2 minutes before", isOn: $settings.p.meetingVoice)
                    HStack(spacing: 6) { Button("Test now") { meetings.preview() }.buttonStyle(Pill()); Button("Test for real") { meetings.rehearse() }.buttonStyle(Pill()).disabled(meetings.trial != nil).help("A made-up meeting in 2½ minutes, with every alert at its real time") }
                    if meetings.trial != nil { Text("A test meeting is on its way. The voice comes 2 minutes before it.").small().fixedSize(horizontal: false, vertical: true) }
                    Spacer(minLength: 0)
                }.toggleStyle(.checkbox).font(.system(size: 12)).foregroundStyle(Ink.text)
            }.frame(width: 236)
        }
    }
}

