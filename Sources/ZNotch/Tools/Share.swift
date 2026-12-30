import AppKit
import ZNotchCore
import SwiftUI

struct ShareButton: View {
    let urls: [URL]
    @EnvironmentObject var panel: PanelState
    @State private var sheet = ShareSheet()
    var body: some View { Button("Share…") { sheet.show(urls, panel) }.buttonStyle(Pill()).background(ShareAnchor(sheet: sheet)) }
}
/// Opens the system share sheet and keeps the panel open while it is up.
@MainActor final class ShareSheet: NSObject, NSSharingServicePickerDelegate {
    weak var anchor: NSView?
    private var panel: PanelState?, picker: NSSharingServicePicker?
    func show(_ urls: [URL], _ panel: PanelState) {
        guard !urls.isEmpty, let anchor, picker == nil else { return }
        let p = NSSharingServicePicker(items: urls)
        p.delegate = self; picker = p; self.panel = panel; panel.hold += 1
        p.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }
    nonisolated func sharingServicePicker(_ p: NSSharingServicePicker, didChoose s: NSSharingService?) {
        MainActor.assumeIsolated { if let panel { panel.hold = max(0, panel.hold - 1) }; picker = nil }
    }
}
private struct ShareAnchor: NSViewRepresentable {
    let sheet: ShareSheet
    func makeNSView(context: Context) -> NSView { let v = NSView(); sheet.anchor = v; return v }
    func updateNSView(_ v: NSView, context: Context) { sheet.anchor = v }
}

