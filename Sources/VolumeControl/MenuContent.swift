import SwiftUI
import VolumeControlCore

/// The panel shown when the menu bar icon is clicked.
struct MenuContent: View {
    let monitor: OutputDeviceMonitor
    let volume: SoftwareVolumeController
    let keys: MediaKeyInterceptor
    let loginItem: LoginItem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            OutputStatus(state: monitor.state)
            if case .ready(_, .software) = monitor.state {
                Divider()
                SoftwareVolumeSection(volume: volume, keys: keys)
            }
            Divider()
            LoginItemToggle(loginItem: loginItem)
            Divider()
            MenuFooter()
        }
        .padding(14)
        .frame(width: 300, alignment: .leading)
    }
}

/// About and Quit buttons, with the app's version.
private struct MenuFooter: View {
    private let version = AppVersion(infoDictionary: Bundle.main.infoDictionary)

    var body: some View {
        HStack(spacing: 8) {
            Button("About") {
                // A menu bar app isn't frontmost, so bring it forward or the window opens behind.
                NSApplication.shared.activate()
                NSApplication.shared.orderFrontStandardAboutPanel(nil)
            }
            .glassButton()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
            .glassButton()
            Spacer()
            Text(version.displayText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Lines describing the current sound output and how its volume is controlled.
private struct OutputStatus: View {
    let state: OutputDeviceMonitor.State

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch state {
            case .idle:
                Text("Checking sound output…")
            case .noOutput:
                Text("No sound output")
            case let .ready(device, method):
                Text(device.name).font(.headline)
                Text("\(device.transport.displayName) · Volume: \(method.displayName)")
                    .foregroundStyle(.secondary)
                if method == .system {
                    Text("macOS controls this device's volume.")
                        .foregroundStyle(.secondary)
                }
            case let .failed(message):
                Text(message).foregroundStyle(.red)
            }
        }
    }
}

/// On/off switch and slider for a device without its own volume control.
private struct SoftwareVolumeSection: View {
    let volume: SoftwareVolumeController
    let keys: MediaKeyInterceptor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Software volume", isOn: Binding(
                get: { volume.isEnabled },
                set: { volume.setEnabled($0) }
            ))
            .toggleStyle(.switch)

            switch volume.status {
            case .running:
                HStack {
                    Button {
                        volume.press(.mute, fine: false)
                    } label: {
                        Image(systemName: volume.isMuted ? "speaker.slash.fill" : "speaker.fill")
                            .foregroundStyle(volume.isMuted ? .red : .secondary)
                            .frame(width: 18)
                    }
                    .glassIconButton()
                    .help(volume.isMuted ? "Unmute" : "Mute")
                    Slider(value: Binding(
                        get: { volume.level },
                        set: { volume.setLevel($0) }
                    ))
                    Text(volume.isMuted ? "Muted" : "\(Int((volume.level * 100).rounded()))%")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
                if keys.needsAccessibility {
                    AccessibilityNotice()
                }
            case .off:
                Text("Sound goes to this device at full level.")
                    .foregroundStyle(.secondary)
            case let .failed(message):
                Text(message).foregroundStyle(.red)
            case .notNeeded:
                EmptyView()
            }
        }
    }
}

/// Shown while the volume keys can't be caught because Accessibility permission is missing.
private struct AccessibilityNotice: View {
    private static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("To use the volume keys, allow VolumeControl in Accessibility.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let url = Self.settingsURL {
                Button("Open Accessibility Settings") {
                    NSWorkspace.shared.open(url)
                }
                .glassButton()
            }
        }
    }
}

/// "Launch at login" switch, with a note when macOS needs approval.
private struct LoginItemToggle: View {
    let loginItem: LoginItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Launch at login", isOn: Binding(
                get: { loginItem.isEnabled },
                set: { loginItem.setEnabled($0) }
            ))
            .toggleStyle(.switch)
            if let message = loginItem.message {
                Text(message)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { loginItem.refresh() }
    }
}
