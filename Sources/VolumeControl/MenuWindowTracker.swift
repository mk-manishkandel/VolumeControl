import AppKit
import SwiftUI

/// Keeps hold of the menu panel's window, to tell whether it is open and to close it.
@MainActor
final class MenuWindowTracker {
    private static let escapeKeyCode: UInt16 = 53

    private weak var window: NSWindow?
    private var escapeMonitor: Any?

    /// True while the menu panel is on screen.
    var isOpen: Bool { window?.isVisible == true }

    func attach(_ window: NSWindow?) {
        self.window = window
        // Deliberately nothing else here. The MenuBarExtra `.window` style is
        // a system Liquid Glass panel in macOS 26: Apple draws its
        // background, corner radius, edge and shadow, and the system places
        // it under the menu bar icon. Overriding how it looks kept producing
        // a second border and square corners. Moving it is different — see
        // anchorTop below — and only ever moves it, never draws anything.
    }

    /// Pins the panel's top just under the menu bar on its screen, if it has
    /// drifted. Called from MenuContent after every size change (see the
    /// onGeometryChange there): a window keeps its bottom-left origin when
    /// its height changes, so expanding a section grows the panel down but
    /// collapsing one shrinks it from the top, and the system does not put
    /// it back. Anchoring after SwiftUI has laid out the new size sticks —
    /// the earlier resize observer did not, because the layout undid it.
    func anchorTop() {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let top = screen.visibleFrame.maxY
        guard abs(window.frame.maxY - top) > 0.5 else { return }
        window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
    }

    /// Closes the panel when Esc is pressed in it. An info popover has its own window,
    /// so Esc there closes only the popover, as usual.
    func startClosingOnEscape() {
        // Local monitors run on the main thread, for events this app receives.
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { @MainActor [weak self] event in
            guard let self, event.keyCode == Self.escapeKeyCode,
                  let window = self.window, event.window === window
            else { return event }
            window.close()
            return nil
        }
    }

    func stop() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }
}

/// Reports the window a SwiftUI view is placed in.
struct WindowReader: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        WindowReportingView(onWindow: onWindow)
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class WindowReportingView: NSView {
        let onWindow: (NSWindow?) -> Void

        init(onWindow: @escaping (NSWindow?) -> Void) {
            self.onWindow = onWindow
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindow(window)
        }
    }
}
