import SwiftUI
import VolumeControlCore

/// The panel shown when the menu bar icon is clicked: the output, its volume, settings and footer.
///
/// The popover it lives in already is the system panel (Liquid Glass in
/// macOS 26). The sections inside it are frosted cards — a plain fill, not
/// more glass, and no flat dividers — per Apple's rule: never glass on glass.
struct MenuContent: View {
    let monitor: OutputDeviceMonitor
    let volume: SoftwareVolumeController
    let mixer: PerAppMixer
    let priority: DevicePriorityController
    let keys: MediaKeyInterceptor
    let loginItem: LoginItem
    let reporter: ProblemReporter
    let updater: AppUpdater
    let panelState: PanelState
    /// Half the height of the screen the icon is on. The panel never
    /// grows taller than this; beyond it the sections scroll inside.
    /// (Set by MenuPopoverController, from the screen the status item is on.)
    let panelHeightCap: CGFloat

    /// The most room the sections area may take: the panel cap less the
    /// header, volume slider, footer rows, footer and padding (about 290).
    private var sectionsCap: CGFloat { max(panelHeightCap - 290, 120) }

    /// Width of the custom scrollbar beside the sections.
    private let scrollBarWidth: CGFloat = 4
    /// How far the scrollbar sits into the panel's 16-point right margin,
    /// clear of the cards' edge.
    private let scrollBarInset: CGFloat = 10

    /// The sections' scroll position, for the thin custom scrollbar.
    /// A struct, not a tuple: `onScrollGeometryChange` needs its value
    /// type to conform to Equatable, and tuples cannot.
    private struct ScrollPosition: Equatable {
        var offsetY: CGFloat = 0
        var contentHeight: CGFloat = 0
        var containerHeight: CGFloat = 0
    }

    /// Settings start collapsed — the panel opens showing the output, the
    /// volume and the two feature summaries, not every row at once.
    @State private var settingsExpanded = false
    /// The sections' full height, measured as they open and close. The
    /// scroll area below is capped from this, so the panel never grows
    /// taller than the screen (see the ScrollView).
    @State private var sectionsHeight: CGFloat?
    /// The scroll position inside the sections area, for the thin custom
    /// scrollbar beside it (see the HStack below).
    @State private var scrollOffsetY: CGFloat = 0
    @State private var scrollContentHeight: CGFloat = 0
    @State private var scrollContainerHeight: CGFloat = 0

    /// The sections area's actual height: its measured height, capped.
    private var sectionsAreaHeight: CGFloat {
        sectionsHeight.map { min($0, sectionsCap) } ?? min(200, sectionsCap)
    }

    /// The custom scrollbar thumb (zero when everything fits, so the
    /// bar is hidden). The bar is an indicator only — scrolling is by
    /// trackpad or mouse wheel, as before.
    private var scrollThumbHeight: CGFloat {
        guard scrollContentHeight > scrollContainerHeight, scrollContainerHeight > 0 else { return 0 }
        return max(24, scrollContainerHeight * (scrollContainerHeight / scrollContentHeight))
    }
    private var scrollThumbOffset: CGFloat {
        guard scrollContentHeight > scrollContainerHeight else { return 0 }
        let maxScroll = scrollContentHeight - scrollContainerHeight
        guard maxScroll > 0 else { return 0 }
        return (scrollOffsetY / maxScroll) * (scrollContainerHeight - scrollThumbHeight)
    }

    private var needsSoftwareVolume: Bool {
        if case .ready(_, .software) = monitor.state { return true }
        return false
    }

    var body: some View {
        // The sections live in a ScrollView whose height is the sections'
        // measured height, capped so the whole panel never grows taller
        // than half the screen (panelHeightCap). Below the cap the panel
        // grows and shrinks freely with its sections — expanding a section
        // grows it downward, collapsing one shrinks it from the bottom,
        // and the popover keeps the top pinned under the menu bar. Above
        // the cap the panel stops growing and the sections scroll inside
        // instead, so Quit stays reachable. The header, volume slider,
        // Report row and footer stay outside the scroll area, so they are
        // always visible. (A ScrollView with no height at all collapses
        // the panel to a thin strip, and a locked height hid expanded
        // content below the fold — both were tried before — which is why
        // the height here is measured and capped, not fixed or open.)
        // The scrollbar is a thin custom bar in the panel's right margin,
        // not the system scrollbar floating over the cards.
        VStack(alignment: .leading, spacing: 12) {
            OutputHeader(state: monitor.state, softwareVolumeOn: volume.isEnabled)
            if needsSoftwareVolume, case .running = volume.status {
                VolumeCard(volume: volume)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if needsSoftwareVolume, case .running = volume.status {
                        PerAppMixerSection(mixer: mixer, panelState: panelState)
                    }
                    DevicePrioritySection(priority: priority, monitor: monitor)
                    if needsSoftwareVolume, keys.needsAccessibility, volume.isEnabled {
                        AccessibilityNotice()
                    }
                    // Settings as one frosted card, rows separated by a hairline inside it.
                    // A plain button header, not a DisclosureGroup — the disclosure's
                    // label renders its own font and only its chevron is tappable,
                    // so the section looked different and would not open.
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            settingsExpanded.toggle()
                        } label: {
                            HStack {
                                Text("Settings")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Image(systemName: settingsExpanded ? "chevron.up" : "chevron.down")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if settingsExpanded {
                            VStack(alignment: .leading, spacing: 0) {
                                if needsSoftwareVolume {
                                    SoftwareVolumeRow(volume: volume)
                                    Rectangle()
                                        .fill(.primary.opacity(0.12))
                                        .frame(height: 0.5)
                                        .padding(.vertical, 10)
                                    VolumeSettingsRows(volume: volume)
                                    Rectangle()
                                        .fill(.primary.opacity(0.12))
                                        .frame(height: 0.5)
                                        .padding(.vertical, 10)
                                }
                                LoginItemRow(loginItem: loginItem)
                            if updater.isAvailable {
                                Rectangle()
                                    .fill(.primary.opacity(0.12))
                                    .frame(height: 0.5)
                                    .padding(.vertical, 10)
                                SettingRow(
                                    title: "Check for updates",
                                    detail: "Look for a new version once a day. You choose whether to install it.",
                                    isOn: Binding(get: { updater.automaticallyChecks }, set: { updater.setAutomaticallyChecks($0) })
                                )
                            }
                            }
                            .padding(.top, 10)
                        }
                    }
                    .padding(12)
                    .frostedCard(cornerRadius: 16)
                }
                .onGeometryChange(for: CGSize.self) { proxy in proxy.size } action: { size in
                    if sectionsHeight != size.height {
                        sectionsHeight = size.height
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: ScrollPosition.self) { geometry in
                ScrollPosition(
                    offsetY: geometry.contentOffset.y,
                    contentHeight: geometry.contentSize.height,
                    containerHeight: geometry.containerSize.height
                )
            } action: { _, newValue in
                scrollOffsetY = newValue.offsetY
                scrollContentHeight = newValue.contentHeight
                scrollContainerHeight = newValue.containerHeight
            }
            .frame(height: sectionsAreaHeight)
            .overlay(alignment: .topTrailing) {
                // The bar sits in the panel's right margin, outside the
                // cards, so the cards are always as wide as the volume
                // card above them, whether or not there is anything to
                // scroll.
                if scrollContentHeight > scrollContainerHeight {
                    ZStack(alignment: .top) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(.primary.opacity(0.15))
                            .frame(width: scrollBarWidth)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(.primary.opacity(0.45))
                            .frame(width: scrollBarWidth, height: scrollThumbHeight)
                            .offset(y: scrollThumbOffset)
                    }
                    .frame(width: scrollBarWidth, height: sectionsAreaHeight)
                    .offset(x: scrollBarInset)
                }
            }
            // Report a problem and updates are quiet footer rows, not whole cards.
            VStack(alignment: .leading, spacing: 8) {
                if updater.isAvailable {
                    FooterRow(symbol: "arrow.down.circle", title: "Check for Updates…", trailingSymbol: nil) {
                        updater.checkForUpdates()
                    }
                    .help("See whether a newer VolumeControl is available.")
                }
                FooterRow(symbol: "exclamationmark.bubble", title: "Report a Problem…", trailingSymbol: "arrow.up.forward") {
                    reporter.reportProblem()
                }
                .help("You can review everything before it's sent.")
            }
            MenuFooter()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(width: 304, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            // The menu just opened: find the mixer apps' current processes
            // (an app that relaunched has new process IDs) and rebuild taps.
            mixer.refreshRunningProcesses(RunningAppDiscovery.processes(for: mixer.apps.map(\.bundleID)))
        }
        // No glass here. The popover draws its own system panel (Liquid
        // Glass in macOS 26). Drawing a second glass surface on top of it
        // (glass on glass) is against the Human Interface Guidelines and is
        // what made the corners and borders wrong in 1.2.x.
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

/// A quiet footer row: an icon, a title and an optional trailing symbol.
/// Used for Check for Updates and Report a Problem, which opens a pre-filled
/// GitHub issue for the person to review and submit.
private struct FooterRow: View {
    let symbol: String
    let title: String
    let trailingSymbol: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                Text(title)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                if let trailingSymbol {
                    Image(systemName: trailingSymbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// About and Quit buttons, with the app's version.
private struct MenuFooter: View {
    private let version = AppVersion(infoDictionary: Bundle.main.infoDictionary)

    var body: some View {
        HStack(spacing: 8) {
            Button("About") {
                AboutWindow.show()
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
