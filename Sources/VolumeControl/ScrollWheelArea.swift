import AppKit
import SwiftUI
import VolumeControlCore

extension View {
    /// Calls `action` with the scroll movement (positive is up, one step's
    /// worth per click-wheel notch) while the pointer is over the visible
    /// part of this view, and keeps the scroll from also scrolling the
    /// panel. SwiftUI's Slider doesn't react to the scroll wheel on its own.
    func onScrollWheel(_ action: @escaping (Double) -> Void) -> some View {
        modifier(ScrollWheelModifier(action: action))
    }
}

/// Tracks which part of the view is on screen. Inside a scroll view, a row
/// scrolled out of sight still has its full frame, lying under whatever is
/// above or below the scroll area (the volume card, the footer), so it must
/// only claim scrolls over the part the scroll view shows.
private struct ScrollWheelModifier: ViewModifier {
    let action: (Double) -> Void
    /// The visible part, in the view's own coordinates (top-left origin).
    /// Nil when the view isn't inside a scroll view, so all of it shows.
    @State private var visibleArea: CGRect?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect?.self) { proxy in
                guard let scrollBounds = proxy.bounds(of: .scrollView) else { return nil }
                return CGRect(origin: .zero, size: proxy.size).intersection(scrollBounds)
            } action: { area in
                visibleArea = area
            }
            .background(ScrollWheelArea(action: action, visibleArea: visibleArea))
    }
}

/// An invisible view behind the content that watches scroll events in its
/// window and claims those over its visible area. It sits behind the content,
/// so clicks and drags still reach the slider in front of it.
private struct ScrollWheelArea: NSViewRepresentable {
    let action: (Double) -> Void
    let visibleArea: CGRect?

    func makeNSView(context: Context) -> ScrollWheelView {
        let view = ScrollWheelView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: ScrollWheelView, context: Context) {
        view.action = action
        view.visibleArea = visibleArea
    }
}

private final class ScrollWheelView: NSView {
    var action: ((Double) -> Void)?
    /// See `ScrollWheelModifier.visibleArea`.
    var visibleArea: CGRect?
    private var monitor: Any?

    /// Top-left origin, like SwiftUI, so `visibleArea` needs no conversion.
    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeMonitor()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { @MainActor [weak self] event in
            guard let self, self.claims(event) else { return event }
            let points = ScrollStepper.points(
                deltaY: Double(event.scrollingDeltaY),
                isPrecise: event.hasPreciseScrollingDeltas,
                isDirectionInverted: event.isDirectionInvertedFromDevice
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

    /// Whether the event happened over the visible part of this view, in its window.
    private func claims(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, !isHiddenOrHasHiddenAncestor else { return false }
        let area = (visibleArea ?? bounds).intersection(visibleRect)
        return area.contains(convert(event.locationInWindow, from: nil))
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
