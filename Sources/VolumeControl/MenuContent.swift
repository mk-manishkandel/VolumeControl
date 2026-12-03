import SwiftUI
import VolumeControlCore

/// The panel shown when the menu bar icon is clicked: the output, its volume, settings and footer.
struct MenuContent: View {
    let monitor: OutputDeviceMonitor
    let volume: SoftwareVolumeController
    let keys: MediaKeyInterceptor
    let loginItem: LoginItem
    let reporter: ProblemReporter

    private var needsSoftwareVolume: Bool {
        if case .ready(_, .software) = monitor.state { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OutputHeader(state: monitor.state, softwareVolumeOn: volume.isEnabled)
            if needsSoftwareVolume, case .running = volume.status {
                VolumeCard(volume: volume)
            }
            if needsSoftwareVolume, keys.needsAccessibility, volume.isEnabled {
                AccessibilityNotice()
            }
            Divider()
            MenuSection(title: "Settings") {
                if needsSoftwareVolume {
                    SoftwareVolumeRow(volume: volume)
                }
                LoginItemRow(loginItem: loginItem)
            }
            Divider()
            ReportProblemButton(reporter: reporter)
            Divider()
            MenuFooter()
        }
        .padding(14)
        .frame(width: 300, alignment: .leading)
    }
}

/// A group of rows under a small grey heading, as in Control Center.
struct MenuSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content
        }
    }
}

/// A switch with a title and a one-line explanation under it, plus an optional info button.
struct SettingRow<Info: View>: View {
    let title: String
    let detail: String
    let isOn: Binding<Bool>
    @ViewBuilder let info: Info

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title)
                    info
                }
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }
}

extension SettingRow where Info == EmptyView {
    init(title: String, detail: String, isOn: Binding<Bool>) {
        self.init(title: title, detail: detail, isOn: isOn) { EmptyView() }
    }
}

/// Opens a pre-filled GitHub issue for the person to review and submit.
private struct ReportProblemButton: View {
    let reporter: ProblemReporter

    var body: some View {
        Button {
            reporter.reportProblem()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.bubble")
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Report a Problem…")
                    Text("Opens a GitHub issue with your setup filled in.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.forward")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("You can review everything before it's sent.")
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

/// "Launch at login" row, with a note when macOS needs approval.
private struct LoginItemRow: View {
    let loginItem: LoginItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SettingRow(
                title: "Launch at login",
                detail: "Start VolumeControl when you log in.",
                isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) })
            )
            if let message = loginItem.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { loginItem.refresh() }
    }
}
