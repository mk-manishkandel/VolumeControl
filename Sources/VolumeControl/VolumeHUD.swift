import AppKit
import Observation
import os
import SwiftUI
import VolumeControlCore

/// A Liquid Glass volume display, shown at the top right of the screen you're working on
/// after a volume key press. It springs in, follows the level as it changes, and fades
/// away shortly after. Apple's own display can't be used by other apps.
@MainActor
final class VolumeHUD {
    private static let size = NSSize(width: 280, height: 56)
    private static let screenMargin: CGFloat = 12
    private static let visibleDuration: Duration = .milliseconds(1500)
    /// Long enough for the hide animation to finish before the panel is removed.
    private static let hideAnimationDuration: Duration = .milliseconds(400)
    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "display")

    private let model = HUDModel()
    private lazy var panel = makePanel()
    private var hideTask: Task<Void, Never>?

    func show(deviceName: String, level: Double, isMuted: Bool) {
        model.deviceName = deviceName
        model.level = level
        model.isMuted = isMuted

        if !model.isVisible {
            position(panel)
            panel.orderFrontRegardless()
            Self.logger.notice("Volume display shown at \(NSStringFromRect(self.panel.frame), privacy: .public)")
            // Let the panel draw once in its hidden state, then animate it in;
            // changing it before the first frame would skip the animation.
            DispatchQueue.main.async { [weak self] in
                self?.model.isVisible = true
            }
        }
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: Self.visibleDuration)
            guard !Task.isCancelled, let self else { return }
            model.isVisible = false
            Self.logger.notice("Volume display hiding")
            try? await Task.sleep(for: Self.hideAnimationDuration)
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
            Self.logger.notice("Volume display removed, on screen: \(self.panel.isVisible)")
        }
    }

    /// Top-right of the screen with the active window, where you're looking, as macOS does.
    private func position(_ panel: NSPanel) {
        guard let frame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(
            x: frame.maxX - Self.size.width - Self.screenMargin,
            y: frame.maxY - Self.size.height - Self.screenMargin
        ))
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The glass draws its own edge and shadow; a window shadow would show as a box.
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let hostingView = NSHostingView(rootView: HUDView(model: model))
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        return panel
    }
}

@MainActor
@Observable
private final class HUDModel {
    var deviceName = ""
    var level: Double = 1
    var isMuted = false
    var isVisible = false
}

private struct HUDView: View {
    let model: HUDModel

    var body: some View {
        HStack(spacing: 12) {
            SpeakerIcon(level: model.level, isMuted: model.isMuted)
            VStack(alignment: .leading, spacing: 5) {
                Text(model.deviceName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                LevelBar(fraction: model.isMuted ? 0 : model.level)
            }
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassCapsule()
        .scaleEffect(model.isVisible ? 1 : 0.85)
        .opacity(model.isVisible ? 1 : 0)
        .animation(.spring(duration: 0.35, bounce: 0.3), value: model.isVisible)
        .padding(2)
    }

}

/// The speaker icon the way macOS draws it: one symbol whose sound waves light up
/// gradually with the level, so changing the volume never swaps icons. Only muting
/// swaps to the crossed-out speaker, with the system's replace animation.
private struct SpeakerIcon: View {
    let level: Double
    let isMuted: Bool

    var body: some View {
        Image(
            systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.3.fill",
            variableValue: isMuted ? nil : level
        )
        .font(.title3.weight(.semibold))
        .contentTransition(.symbolEffect(.replace.downUp))
        .animation(.smooth(duration: 0.2), value: isMuted)
        .frame(width: 28, alignment: .leading)
    }
}

/// A continuous bar that glides to the new level: a plain track and a solid
/// accent fill. No gradient, no glow shadow — the glass capsule around it
/// is the only Liquid Glass surface here.
private struct LevelBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.2))
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(geometry.size.width * fraction, fraction > 0 ? 6 : 0))
            }
        }
        .frame(height: 6)
        .animation(.smooth(duration: 0.18), value: fraction)
    }
}
