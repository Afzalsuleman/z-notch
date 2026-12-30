import ZNotchCore
import SwiftUI

/// A small tile for each assistant, drawn from system symbols.
struct AgentMark: View {
    let tool: AgentSession.Tool
    var size: CGFloat = 17
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(LinearGradient(colors: tool == .claude ? [Ink.lamp(0xEE8A62), Ink.lamp(0xCF5B34)] : [Ink.lamp(0x6A8BFF), Ink.lamp(0x3A4FD8)], startPoint: .top, endPoint: .bottom))
            .overlay(Image(systemName: tool == .claude ? "asterisk" : "paperplane.fill").font(.system(size: size * 0.52, weight: .bold)).foregroundStyle(.white))
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Announces that an assistant is waiting. The whole flag is the way to its terminal.
struct AgentFlag: View {
    let session: AgentSession, more: Int
    @Environment(\.model) var model
    var body: some View {
        HStack(spacing: 11) {
            Button { model.agents.jump(session) } label: {
                HStack(spacing: 11) {
                    AgentMark(tool: session.tool, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(session.tool.rawValue) needs your input").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.frameText)
                        (Text(session.need?.text ?? "").foregroundStyle(Ink.lamp(0xFFB454)) + Text(session.folderName.isEmpty ? "" : "  \(session.folderName)").foregroundStyle(Ink.frameSoft) + Text(more > 0 ? "  +\(more)" : "").foregroundStyle(Ink.frameSoft)).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text("Go to terminal").font(.system(size: 12, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 12).frame(height: 28).background(Ink.lamp(0xFFB454), in: Capsule())
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("\(session.tool.rawValue) needs your input. Go to terminal")
            IconButton("xmark", "Dismiss", tint: Ink.frameSoft) { model.agents.dismiss(session) }
        }
    }
}

/// Whatever is being announced: a meeting first, then a waiting assistant.
struct Announcement: View {
    @EnvironmentObject var panel: PanelState
    var body: some View {
        if let f = panel.flag { FlagView(alert: f) } else if let c = panel.calls.first { AgentFlag(session: c, more: panel.calls.count - 1) }
    }
}
/// The same, laid over the open panel.
struct AnnouncementCard: View {
    @EnvironmentObject var panel: PanelState
    var body: some View {
        if panel.flag != nil || !panel.calls.isEmpty {
            Announcement().padding(.horizontal, 10).frame(height: 62).background(.black, in: RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.15)))
        }
    }
}

/// Starts Claude or Copilot on a task, in a new terminal tab.
struct AgentButtons: View {
    let task: String
    @EnvironmentObject var settings: Settings
    @Environment(\.model) var model
    var body: some View {
        ForEach(Model.assistants, id: \.self) { a in
            Button { model.hand(task, to: a) } label: { AgentMark(tool: a) }.buttonStyle(.plain)
                .help("Start \(a.rawValue) on this in a new terminal tab\(settings.p.agentFolder.map { ", in " + URL(fileURLWithPath: $0).lastPathComponent } ?? "")").accessibilityLabel("Start \(a.rawValue) in the terminal")
        }
    }
}
