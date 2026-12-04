import AppKit
import SwiftUI
import VolumeControlCore

/// Sees scroll-wheel events over the menu bar icon.
///
/// The icon itself must stay a plain SwiftUI view: in 1.3.0 the label was
/// an NSHostingView (MenuBarIconScrollView) and the icon vanished — a
/// MenuBarExtra label does not give a hosted NSView a size, so it collapsed
/// to zero. The fix is to keep the label as SwiftUI and put the scroll
/// capture behind it, as a background view sized to the label: the icon
/// image is drawn by the hosting view, not an NSView, so the background
/// view under the pointer still receives the wheel events.
struct IconScrollCaptureView: NSViewRepresentable {
    let onScroll: (Double) -> Void

    func makeNSView(context: Context) -> ScrollCaptureView {
        let view = ScrollCaptureView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ nsView: ScrollCaptureView, context: Context) {
        nsView.onScroll = onScroll
    }

    final class ScrollCaptureView: NSView {
        var onScroll: ((Double) -> Void)?

        override func scrollWheel(with event: NSEvent) {
            onScroll?(event.scrollingDeltaY)
        }
    }
}
