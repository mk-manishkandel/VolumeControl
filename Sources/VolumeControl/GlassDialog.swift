import AppKit
import SwiftUI

/// A Liquid Glass dialog, in the same style as the menu panel and About window.
///
/// The crash-report prompt and the "couldn't open the report" error used
/// `NSAlert`, which macOS draws as a flat standard dialog — the last two
/// app-owned pages that were not glass. This replaces them: one glass surface,
/// filled edge to edge, with glass buttons. It runs modally like `NSAlert`, so
/// the caller still gets a simple yes/no answer back.
@MainActor
enum GlassDialog {
    /// A two-button question. Returns true when the primary button was chosen.
    static func ask(
        title: String, message: String,
        primaryTitle: String, secondaryTitle: String,
        icon: String = "exclamationmark.triangle.fill", tint: Color = .orange
    ) -> Bool {
        run(title: title, message: message, primaryTitle: primaryTitle,
            secondaryTitle: secondaryTitle, icon: icon, tint: tint) == .alertFirstButtonReturn
    }

    /// A one-button message. Returns when the button (or Esc) is pressed.
    static func showInfo(
        title: String, message: String, buttonTitle: String = "OK",
        icon: String = "exclamationmark.circle.fill", tint: Color = .red
    ) {
        _ = run(title: title, message: message, primaryTitle: buttonTitle,
                 secondaryTitle: nil, icon: icon, tint: tint)
    }

    private static func run(
        title: String, message: String,
        primaryTitle: String, secondaryTitle: String?,
        icon: String, tint: Color
    ) -> NSApplication.ModalResponse {
        NSApplication.shared.activate()
        let panel = DialogPanel(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 230),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.hasSecondary = secondaryTitle != nil
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces]
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: DialogView(
            title: title, message: message,
            primaryTitle: primaryTitle, secondaryTitle: secondaryTitle,
            icon: icon, tint: tint
        ) { code in
            NSApplication.shared.stopModal(withCode: code)
        })
        panel.center()
        let response = NSApplication.shared.runModal(for: panel)
        panel.close()
        return response
    }

    /// A borderless panel that can still become key, so its buttons and Esc work.
    /// Esc chooses the secondary button when there is one, otherwise the primary.
    private final class DialogPanel: NSPanel {
        var hasSecondary = false
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 {
                NSApplication.shared.stopModal(withCode: hasSecondary ? .alertSecondButtonReturn : .alertFirstButtonReturn)
                return
            }
            super.keyDown(with: event)
        }
    }
}

/// The dialog content: an icon, a title, a message, and glass buttons.
private struct DialogView: View {
    let title: String
    let message: String
    let primaryTitle: String
    let secondaryTitle: String?
    let icon: String
    let tint: Color
    let onChoice: (NSApplication.ModalResponse) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .glassTintedCircle(tint: tint)
                Text(title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            HStack(spacing: 8) {
                Spacer()
                if let secondaryTitle {
                    Button(secondaryTitle) { onChoice(.alertSecondButtonReturn) }
                        .keyboardShortcut(.cancelAction)
                        .glassButton()
                }
                Button(primaryTitle) { onChoice(.alertFirstButtonReturn) }
                    .keyboardShortcut(.defaultAction)
                    .glassButton()
            }
        }
        .padding(20)
        .frame(width: 360, height: 230, alignment: .topLeading)
        .glassPanel()
    }
}
