import AppKit
import SwiftUI
import VolumeControlCore

extension View {
    /// Calls `action` with the scroll movement (positive is up, one step's
    /// worth per click-wheel notch) while the pointer is over this view,
    /// and keeps the scroll from also scrolling the panel. SwiftUI's
    /// Slider doesn't react to the scroll wheel on its own.
    func onScrollWheel(_ action: @escaping (Double) -> Void) -> some View {
        background(ScrollWheelArea(action: action))
    }
}

/// An invisible view behind the content that watches scroll events in its
/// window and claims those over its own frame. It sits behind the content,
/// so clicks and drags still reach the slider in front of it.
private struct ScrollWheelArea: NSViewRepresentable {
    let action: (Double) -> Void

    func makeNSView(context: Context) -> ScrollWheelView {
        let view = ScrollWheelView()
        view.action = action
        return view
    }

    func updateNSView(_ view: ScrollWheelView, context: Context) {
        view.action = action
    }
}

private final class ScrollWheelView: NSView {
    var action: ((Double) -> Void)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeMonitor()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { @MainActor [weak self] event in
            guard let self, self.claims(event) else { return event }
            let points = ScrollStepper.points(
                deltaY: Double(event.scrollingDeltaY),
                isPrecise: event.hasPreciseScrollingDeltas
            )
            self.action?(points)
            return nil
        }
    }

    override func removeFromSuperview() {
        removeMonitor()
        super.removeFromSuperview()
    }

    isolated deinit {
        removeMonitor()
    }

    /// Whether the event happened over this view, in its window.
    private func claims(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, !isHiddenOrHasHiddenAncestor else { return false }
        return bounds.contains(convert(event.locationInWindow, from: nil))
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
