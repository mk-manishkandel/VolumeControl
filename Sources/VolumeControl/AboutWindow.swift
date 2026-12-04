import AppKit
import SwiftUI
import VolumeControlCore

/// The About window, in the same Liquid Glass as the rest of the app.
///
/// The standard About panel (`orderFrontStandardAboutPanel`) is drawn by macOS
/// and does not use the app's glass style, so it looked flat next to the menu
/// panel. This is a custom borderless panel instead: one glass surface, filled
/// edge to edge, with the app icon, version and links, and a Done button.
/// Esc closes it too.
@MainActor
enum AboutWindow {
    private static var panel: AboutPanel?

    static func show() {
        if let panel, panel.isVisible {
            NSApplication.shared.activate()
            panel.makeKeyAndOrderFront(nil)
            return
        }
        NSApplication.shared.activate()
        let panel = AboutPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 420),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The glass draws its own edge and shadow; a window shadow would show as a box.
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces]
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: AboutView(onClose: { panel.close() }))
        panel.center()
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    /// A borderless panel that can still become key, so its buttons and Esc work.
    private final class AboutPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }

        override func keyDown(with event: NSEvent) {
            // Esc closes the window.
            if event.keyCode == 53 {
                close()
                return
            }
            super.keyDown(with: event)
        }
    }
}

/// The About content: icon, name, version, what the app does, and links.
private struct AboutView: View {
    private let version = AppVersion(infoDictionary: Bundle.main.infoDictionary)
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                // No manual clip or shadow: the app icon already has its
                // own shape, and glass draws its own edge and shadow.
            Text("VolumeControl")
                .font(.title2.weight(.semibold))
            Text(version.displayText)
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("Volume keys for TVs and monitors on your Mac.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Rectangle()
                .fill(.primary.opacity(0.12))
                .frame(height: 0.5)
                .padding(.vertical, 4)
            Text("macOS 15 or later · Apple silicon")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("© 2026 mk-manishkandel · MIT License")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            HStack(spacing: 8) {
                Button {
                    if let url = URL(string: "https://github.com/mk-manishkandel/VolumeControl") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label("GitHub", systemImage: "arrow.up.forward")
                }
                .glassButton()
                Spacer()
                Button("Done") { onClose() }
                    .keyboardShortcut(.cancelAction)
                    .glassButton()
            }
        }
        .padding(24)
        .frame(width: 340, height: 420)
        .glassPanel()
    }
}
