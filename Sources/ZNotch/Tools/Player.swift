import ZNotchCore
import SwiftUI

/// The song's cover, or a drawn note when the player has none.
struct CoverArt: View {
    var size: CGFloat
    @EnvironmentObject var media: NowPlaying
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.16, style: .continuous), idle = media.track == nil
        Group {
            if let i = media.cover { Image(nsImage: i).resizable().aspectRatio(contentMode: .fill) } else {
                LinearGradient(colors: idle ? [Ink.line, Ink.line] : [Ink.lamp(0xFF7A9A), Ink.lamp(0x7B3FE4)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(Image(systemName: "music.note").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(idle ? Ink.soft : .white))
            }
        }.frame(width: size, height: size).clipShape(shape).accessibilityHidden(true)
    }
}

/// Drag or click anywhere on the line to move through the song.
struct SeekBar: View {
    var tint = Ink.text
    @EnvironmentObject var media: NowPlaying
    @State private var drag: Double?
    var body: some View {
        if let h = media.head, h.duration > 0 {
            TimelineView(.periodic(from: .now, by: h.playing ? 1 : 60)) { c in
                let p = drag ?? h.now(c.date)
                HStack(spacing: 7) {
                    time(p)
                    GeometryReader { g in
                        let w = g.size.width, x = w * p / h.duration
                        ZStack(alignment: .leading) {
                            Capsule().fill(Ink.line).frame(height: 4)
                            Capsule().fill(tint).frame(width: max(4, x), height: 4)
                            Circle().fill(tint).frame(width: drag == nil ? 9 : 12, height: drag == nil ? 9 : 12).position(x: min(max(5, x), w - 5), y: g.size.height / 2)
                        }.frame(maxHeight: .infinity).contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0).onChanged { drag = h.clamp($0.location.x / max(1, w) * h.duration) }.onEnded { media.seek($0.location.x / max(1, w) * h.duration); drag = nil })
                    }.frame(height: 16)
                    time(h.duration)
                }
                .accessibilityElement().accessibilityLabel("Position in song").accessibilityValue("\(Format.clock(p)) of \(Format.clock(h.duration))")
                .accessibilityAdjustableAction { media.skip($0 == .increment ? 15 : -15) }
            }
        }
    }
    private func time(_ s: Double) -> some View { Text(Format.clock(s)).font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(Ink.soft).fixedSize() }
}
