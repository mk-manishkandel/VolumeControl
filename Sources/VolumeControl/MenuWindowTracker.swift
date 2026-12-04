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
        // Deliberately nothing else. The MenuBarExtra `.window` style is a
        // system Liquid Glass panel in macOS 26: Apple draws its background,
        // corner radius, edge and shadow. Overriding them — transparent
        // window, manual layer corner radius, custom glass on top — is what
        // kept producing a second border and square corners. Leave it alone.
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
