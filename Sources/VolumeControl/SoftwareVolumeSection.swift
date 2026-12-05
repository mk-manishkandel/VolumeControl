import SwiftUI
import VolumeControlCore

/// Mute button, slider, level and night mode button, in a frosted card on the system glass panel, while software volume is running.
struct VolumeCard: View {
    let volume: SoftwareVolumeController

    var body: some View {
        HStack(spacing: 8) {
            Button {
                volume.press(.mute, fine: false)
            } label: {
                Image(systemName: volume.isMuted ? "speaker.slash.fill" : "speaker.fill")
                    .foregroundStyle(volume.isMuted ? .red : .secondary)
                    .frame(width: 18)
                    .contentTransition(.symbolEffect(.replace))
            }
            .glassIconButton()
            .help(volume.isMuted ? "Unmute" : "Mute")
            .accessibilityLabel(volume.isMuted ? "Unmute" : "Mute")
            // The system Slider, not a custom-drawn one. Built with the
            // macOS 26 SDK it picks up Liquid Glass automatically — the thumb
            // becomes glass while it is dragged, per Apple's docs — with the
            // right contrast in light and dark mode, and no manual track,
            // gradient, stroke or shadow to fight the system.
            // The slider stops at the device's maximum cap, so the cap is
            // enforced by the control itself, not just by the gain path.
            Slider(value: Binding(get: { volume.level }, set: { volume.setLevel($0) }), in: 0...volume.maxLevel)
                .accessibilityLabel(volume.maxLevel < 1 ? "Volume, capped at \(Int((volume.maxLevel * 100).rounded())) percent" : "Volume")
            Text(volume.isMuted ? "Muted" : "\(Int((volume.level * 100).rounded()))%")
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
            Button {
                volume.setNightMode(!volume.preferences.nightMode)
            } label: {
                Image(systemName: volume.preferences.nightMode ? "moon.fill" : "moon")
                    .foregroundStyle(volume.preferences.nightMode ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: 18)
                    .contentTransition(.symbolEffect(.replace))
            }
            .glassIconButton()
            .help(volume.preferences.nightMode
                ? "Night mode is on: quiet speech is louder and loud scenes are softer. Click to turn it off."
                : "Turn on night mode: quiet speech gets louder and loud scenes get softer.")
            .accessibilityLabel("Night mode")
            .accessibilityValue(volume.preferences.nightMode ? "On" : "Off")
        }
        .padding(8)
        .frostedCard(cornerRadius: 16)
        // Scrolling anywhere on the card moves the volume, a step at a time.
        .onScrollWheel { points in _ = volume.scrollSlider(by: points) }
    }
}

/// The "Software volume" switch, its current effect in one line, and an info button.
struct SoftwareVolumeRow: View {
    let volume: SoftwareVolumeController
    @State private var showsInfo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SettingRow(
                title: "Software volume",
                detail: detail,
                isOn: Binding(get: { volume.isEnabled }, set: { volume.setEnabled($0) })
            ) {
                Button {
                    showsInfo.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .smallIconGlyph()
                }
                .glassIconButton()
                .help("What is software volume?")
                .accessibilityLabel("About software volume")
                .popover(isPresented: $showsInfo, arrowEdge: .bottom) {
                    SoftwareVolumeInfo()
                }
            }
            if case let .failed(message) = volume.status {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var detail: String {
        volume.isEnabled
            ? "The volume keys and slider control this device."
            : "Off: sound plays at full level."
    }
}

/// What software volume is, what on and off do, and a tip, shown from the info button.
private struct SoftwareVolumeInfo: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Software volume", systemImage: "speaker.wave.2.fill")
                .font(.headline)
            Text("This TV or monitor doesn't let macOS change its volume. VolumeControl lowers the sound on your Mac before it's sent, so the volume keys, slider and mute work.")
                .fixedSize(horizontal: false, vertical: true)
            InfoPoint(symbol: "checkmark.circle.fill", tint: .green, title: "On",
                      text: "Volume keys, the slider and mute control this device. Its level is remembered.")
            InfoPoint(symbol: "xmark.circle.fill", tint: .secondary, title: "Off",
                      text: "Sound goes to the device at full level. Use the TV's remote or the monitor's buttons.")
            InfoPoint(symbol: "lightbulb.fill", tint: .yellow, title: "Tip",
                      text: "Set the TV's or monitor's own volume to a comfortable maximum once, then control it from the Mac.")
            InfoPoint(symbol: "lock.fill", tint: .blue, title: "Private",
                      text: "Audio is never recorded, saved or sent anywhere.")
        }
        .font(.callout)
        .padding(16)
        .frame(width: 290)
        // No glass here either. A SwiftUI popover is already a system Liquid
        // Glass panel; its content is the content layer, not glass.
    }
}

/// One titled point in an info popover. Shared by the software-volume and
/// per-app-volume popovers.
struct InfoPoint: View {
    let symbol: String
    let tint: Color
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 16)
            (Text(title).bold() + Text("  ") + Text(text).foregroundStyle(.secondary))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Shown while the volume keys can't be caught because Accessibility permission is missing.
struct AccessibilityNotice: View {
    private static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text("To use the volume keys, allow VolumeControl in Accessibility.")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                if let url = Self.settingsURL {
                    Button("Open Accessibility Settings") {
                        NSWorkspace.shared.open(url)
                    }
                    .controlSize(.small)
                    .glassButton()
                }
            }
        }
        .padding(10)
        .frostedCard(cornerRadius: 16)
    }
}
