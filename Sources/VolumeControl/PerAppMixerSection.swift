import AppKit
import SwiftUI
import VolumeControlCore

/// The per-app volume mixer in the menu panel: a slider and mute per app,
/// the apps playing sound now, an add-app menu, and the exclusion list.
///
/// Only shown while software volume is running. Per-app volumes are a
/// fraction of the master volume, so they can never exceed the master level
/// or its maximum cap. Plain system controls in a frosted card — the
/// MenuBarExtra `.window` already is the Liquid Glass panel.
struct PerAppMixerSection: View {
    let mixer: PerAppMixer
    let panelState: PanelState
    /// The volume keys' step count; scrolling over an app's slider moves it
    /// by the same step.
    let stepCount: Int
    @State private var showsInfo = false
    @State private var showsExcluded = false
    /// Apps playing sound now that aren't in the mixer, refreshed while the
    /// menu is open (the task below restarts when it opens and stops when
    /// it closes).
    @State private var playingApps = PlayingAppsMonitor()
    /// Collapsed when empty, open once apps are added — the empty state is
    /// one line, not a paragraph, so the panel stays short.
    @State private var isExpanded: Bool

    init(mixer: PerAppMixer, panelState: PanelState, stepCount: Int) {
        self.mixer = mixer
        self.panelState = panelState
        self.stepCount = stepCount
        _isExpanded = State(initialValue: !mixer.apps.isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Same header as the other sections: title, summary, chevron —
            // nothing else. The Add app menu and info button lived here
            // before and squeezed the row so the title and the menu both
            // truncated; they now live inside, once the section is open.
            Button {
                isExpanded.toggle()
            } label: {
                HStack {
                    Text("Per-app volume")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isExpanded ? "Hide per-app volume" : "Show per-app volume")
            if isExpanded {
            HStack(spacing: 6) {
                AddAppMenu(mixer: mixer)
                Spacer()
                Button {
                    showsInfo.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .smallIconGlyph()
                }
                .glassIconButton()
                .help("What is per-app volume?")
                .accessibilityLabel("About per-app volume")
                .popover(isPresented: $showsInfo, arrowEdge: .bottom) {
                    PerAppMixerInfo()
                }
            }
            if mixer.apps.isEmpty && playingApps.playing.isEmpty {
                Text("No apps yet — play something, or add an app to control it separately from the master volume.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(mixer.apps, id: \.bundleID) { app in
                    HairlineDivider()
                    AppVolumeRow(mixer: mixer, app: app, stepCount: stepCount)
                }
            }
            if !playingApps.playing.isEmpty {
                Text("Playing now")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, mixer.apps.isEmpty ? 0 : 4)
                ForEach(playingApps.playing) { app in
                    HairlineDivider()
                    PlayingAppRow(mixer: mixer, app: app, monitor: playingApps, stepCount: stepCount)
                }
            }
            if let status = mixer.status {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !mixer.excludedBundleIDs.isEmpty {
                Button {
                    showsExcluded.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Text("Excluded apps (\(mixer.excludedBundleIDs.count))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Image(systemName: showsExcluded ? "chevron.up" : "chevron.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                if showsExcluded {
                    ForEach(Array(mixer.excludedBundleIDs).sorted(), id: \.self) { bundleID in
                        HStack {
                            Text(bundleID)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Button("Allow") {
                                mixer.unexcludeApp(bundleID: bundleID)
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
            } // isExpanded
        }
        .padding(12)
        .frostedCard(cornerRadius: 16)
        .task(id: panelState.isOpen) {
            guard panelState.isOpen else { return }
            await playingApps.keepRefreshing(mixer: mixer)
        }
    }

    /// The header's summary: the mixer's apps, or else what is playing.
    private var summary: String {
        if !mixer.apps.isEmpty {
            return "\(mixer.apps.count) app\(mixer.apps.count == 1 ? "" : "s")"
        }
        return playingApps.playing.isEmpty ? "No apps" : "\(playingApps.playing.count) playing"
    }
}

/// An app playing sound now that isn't in the mixer yet. It plays at master
/// volume until its slider or mute is used; then it joins the mixer at that
/// setting. The slider takes effect when let go, because the row moves into
/// the mixer's list as soon as the app is added; while it is being dragged
/// the row is held in the list, even if the app goes quiet.
private struct PlayingAppRow: View {
    let mixer: PerAppMixer
    let app: MixerCandidate
    let monitor: PlayingAppsMonitor
    let stepCount: Int
    @State private var level: Double = 1
    @State private var scrollStepper = ScrollStepper()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AppRowHeader(bundleID: app.bundleID, name: app.displayName) {
                Label("Playing", systemImage: "waveform")
                    .labelStyle(.titleAndIcon)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Playing at master volume. Move the slider to give it its own volume.")
            }
            VolumeRow(
                level: level,
                isMuted: false,
                name: app.displayName,
                onMute: {
                    mixer.addRunningApp(app, isMuted: true)
                    monitor.refresh(mixer: mixer)
                },
                slider: Slider(value: $level, in: 0...1) { isEditing in
                    if isEditing {
                        monitor.hold(app.bundleID)
                        return
                    }
                    monitor.release(app.bundleID)
                    // A click that leaves the slider at 100% changes nothing,
                    // so it doesn't add the app (and tap it) for nothing.
                    guard level < 1 else { return }
                    mixer.addRunningApp(app, level: level)
                    monitor.refresh(mixer: mixer)
                }
            )
            .onScrollWheel { points in
                // Scrolling down a step adds the app at that level at once;
                // it is already at 100%, so scrolling up changes nothing.
                let steps = scrollStepper.add(points)
                let grid = Double(max(stepCount, 1))
                let newLevel = min(max(((level * grid).rounded() + Double(steps)) / grid, 0), 1)
                guard newLevel < 1 else { return }
                mixer.addRunningApp(app, level: newLevel)
                monitor.refresh(mixer: mixer)
            }
        }
    }
}

/// One app in the mixer: its icon and name on top, with the on/off switch
/// and a menu for removing it; mute, slider and level below.
private struct AppVolumeRow: View {
    let mixer: PerAppMixer
    let app: AppVolume
    let stepCount: Int
    @State private var scrollStepper = ScrollStepper()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AppRowHeader(bundleID: app.bundleID, name: app.displayName) {
                Toggle("Control \(app.displayName) separately", isOn: Binding(
                    get: { app.isEnabled },
                    set: { mixer.setEnabled($0, forBundleID: app.bundleID) }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .help(app.isEnabled
                    ? "On: \(app.displayName) has its own volume. Turn off to play it at master volume, keeping its setting."
                    : "Off: \(app.displayName) plays at master volume. Turn on to use its own volume again.")
                Menu {
                    Button("Remove from Mixer") {
                        mixer.removeApp(bundleID: app.bundleID)
                    }
                    Button("Never Control Separately") {
                        mixer.excludeApp(bundleID: app.bundleID)
                    }
                    .help("For calling and music-making apps, which can break under per-app volume.")
                } label: {
                    Image(systemName: "ellipsis")
                        .smallIconGlyph()
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .glassIconButton()
                .fixedSize()
                .help("More for \(app.displayName)")
                .accessibilityLabel("More for \(app.displayName)")
            }
            .opacity(app.isEnabled ? 1 : 0.6)
            VolumeRow(
                level: app.level,
                isMuted: app.isMuted,
                name: app.displayName,
                onMute: { mixer.setMuted(!app.isMuted, forBundleID: app.bundleID) },
                slider: Slider(value: Binding(
                    get: { app.level },
                    set: { mixer.setLevel($0, forBundleID: app.bundleID) }
                ), in: 0...1)
            )
            .disabled(!app.isEnabled)
            .onScrollWheel { points in
                guard app.isEnabled else { return }
                mixer.nudgeLevel(steps: scrollStepper.add(points), stepCount: stepCount, forBundleID: app.bundleID)
            }
        }
    }
}

/// An app's icon and name, with controls on the right.
private struct AppRowHeader<Trailing: View>: View {
    let bundleID: String
    let name: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 6) {
            AppIcon(bundleID: bundleID)
            Text(name)
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            trailing
        }
    }
}

/// Mute, slider and level: the same layout as the master volume card.
private struct VolumeRow<SliderView: View>: View {
    let level: Double
    let isMuted: Bool
    let name: String
    let onMute: () -> Void
    let slider: SliderView

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onMute) {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.fill")
                    .foregroundStyle(isMuted ? .red : .secondary)
                    .frame(width: 18)
                    .contentTransition(.symbolEffect(.replace))
            }
            .glassIconButton()
            .help(isMuted ? "Unmute \(name)" : "Mute \(name)")
            .accessibilityLabel(isMuted ? "Unmute \(name)" : "Mute \(name)")
            slider
                .accessibilityLabel("\(name) volume")
            Text(isMuted ? "Muted" : "\(Int((level * 100).rounded()))%")
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
    }
}

/// The app's own icon, small, from where macOS has it installed.
private struct AppIcon: View {
    let bundleID: String
    private static let size: CGFloat = 16

    var body: some View {
        Group {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
            } else {
                Image(systemName: "app")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: Self.size, height: Self.size)
        .accessibilityHidden(true)
    }
}

/// A compact menu of the apps running now that aren't already in the mixer.
private struct AddAppMenu: View {
    let mixer: PerAppMixer

    var body: some View {
        Menu {
            let candidates = RunningAppDiscovery.runningApps().filter { app in
                !mixer.apps.contains { $0.bundleID == app.bundleID }
                    && !mixer.excludedBundleIDs.contains(app.bundleID)
            }
            if candidates.isEmpty {
                Text("No other apps running")
            } else {
                ForEach(candidates) { app in
                    Button(app.displayName) {
                        mixer.addRunningApp(app)
                    }
                }
            }
        } label: {
            Label("Add App", systemImage: "plus")
                .font(.callout)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .glassButton()
        .controlSize(.small)
        .fixedSize()
        .help("Add any app running now to control its volume separately, even if it isn't playing yet.")
    }
}

/// What per-app volume is, and why macOS shows the recording dot for it.
private struct PerAppMixerInfo: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Per-app volume", systemImage: "speaker.wave.2.fill")
                .font(.headline)
            Text("Apps playing sound show up here on their own. Move an app's slider and it gets its own volume, as a fraction of the master volume. Other apps play at master volume, as before.")
                .fixedSize(horizontal: false, vertical: true)
            InfoPoint(symbol: "record.circle.fill", tint: .orange, title: "Recording dot",
                      text: "macOS shows the orange recording dot while per-app volume is on. VolumeControl only lowers the sound — audio is never recorded, saved or sent anywhere.")
            InfoPoint(symbol: "phone.down.fill", tint: .blue, title: "Calling apps",
                      text: "Don't add calling or music-making apps: tapping them can break echo cancellation. Use \"Don't control\" to keep them out for good.")
            InfoPoint(symbol: "safari.fill", tint: .secondary, title: "Browsers",
                      text: "A browser's tabs share one slider — taps are per process, and a browser mixes its tabs in one helper process.")
        }
        .font(.callout)
        .padding(16)
        .frame(width: 290)
    }
}
