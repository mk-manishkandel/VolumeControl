import SwiftUI
import VolumeControlCore

/// Night mode, step size, scroll-over-icon and the per-device maximum cap, in the menu's
/// Settings card. Plain system controls only — the MenuBarExtra `.window`
/// already is the Liquid Glass panel, so nothing here draws glass.
struct VolumeSettingsRows: View {
    let volume: SoftwareVolumeController

    /// The cap choices offered, as levels. 1 is "no cap".
    private static let capOptions: [Double] = [1, 0.9, 0.8, 0.7, 0.6, 0.5]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingRow(
                title: "Night mode",
                detail: "Quiet speech gets louder and loud scenes get softer, like a soundbar's night mode.",
                isOn: Binding(get: { volume.preferences.nightMode }, set: { volume.setNightMode($0) })
            )

            Picker("Key-press step", selection: Binding(
                get: { volume.preferences.stepCount },
                set: { volume.setStepCount($0) }
            )) {
                ForEach(VolumePreferences.stepCountOptions, id: \.self) { steps in
                    Text(VolumePreferences.label(forStepCount: steps)).tag(steps)
                }
            }
            .pickerStyle(.menu)
            .font(.callout)
            .help("How much one volume-key press changes the volume. Shift+Option still moves a quarter step.")

            SettingRow(
                title: "Scroll over the icon",
                detail: "Scrolling over the menu bar icon changes the volume.",
                isOn: Binding(
                    get: { volume.preferences.scrollToChangeVolume },
                    set: { volume.setScrollToChangeVolume($0) }
                )
            )

            Picker("Maximum volume", selection: Binding(
                get: { volume.maxLevel },
                set: { volume.setMaximumLevel($0) }
            )) {
                ForEach(Self.capOptions, id: \.self) { cap in
                    Text(Self.capLabel(cap)).tag(cap)
                }
            }
            .pickerStyle(.menu)
            .font(.callout)
            .help("The highest volume this device can reach. Keys, slider, scroll and per-app volumes can never go above it.")
        }
    }

    private static func capLabel(_ cap: Double) -> String {
        cap >= 1 ? "No cap · 100%" : "Capped at \(Int((cap * 100).rounded()))%"
    }
}
