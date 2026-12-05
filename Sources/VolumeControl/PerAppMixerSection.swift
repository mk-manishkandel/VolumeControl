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
    @State private var showsInfo = false
    @State private var showsExcluded = false
    /// Apps playing sound now that aren't in the mixer, refreshed while the
    /// menu is open (the task below restarts when it opens and stops when
    /// it closes).
    @State private var playingApps = PlayingAppsMonitor()
    /// Collapsed when empty, open once apps are added — the empty state is
    /// one line, not a paragraph, so the panel stays short.
    @State private var isExpanded: Bool

    init(mixer: PerAppMixer, panelState: PanelState) {
        self.mixer = mixer
        self.panelState = panelState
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
            HStack(spacing: 4) {
                AddAppMenu(mixer: mixer)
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
                Spacer()
            }
            if mixer.apps.isEmpty && playingApps.playing.isEmpty {
                Text("No apps yet — play something, or add an app to control it separately from the master volume.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(mixer.apps, id: \.bundleID) { app in
                    AppVolumeRow(mixer: mixer, app: app)
                }
            }
            if !playingApps.playing.isEmpty {
                Text("Playing now")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, mixer.apps.isEmpty ? 0 : 4)
                ForEach(playingApps.playing) { app in
                    PlayingAppRow(mixer: mixer, app: app, monitor: playingApps)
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
    @State private var level: Double = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    mixer.addRunningApp(app, isMuted: true)
                    monitor.refresh(mixer: mixer)
                } label: {
                    Image(systemName: "speaker.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                }
                .glassIconButton()
                .help("Mute \(app.displayName)")
                .accessibilityLabel("Mute \(app.displayName)")
                Slider(value: $level, in: 0...1) { isEditing in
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
                .accessibilityLabel("\(app.displayName) volume")
                .help("Set \(app.displayName)'s own volume. It joins your mixer when you let go.")
                Text("\(Int((level * 100).rounded()))%")
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
            Text(app.displayName)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

/// One app's row: mute, slider, level, an on/off switch and remove.
private struct AppVolumeRow: View {
    let mixer: PerAppMixer
    let app: AppVolume

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    mixer.setMuted(!app.isMuted, forBundleID: app.bundleID)
                } label: {
                    Image(systemName: app.isMuted ? "speaker.slash.fill" : "speaker.fill")
                        .foregroundStyle(app.isMuted ? .red : .secondary)
                        .frame(width: 18)
                }
                .glassIconButton()
                .help(app.isMuted ? "Unmute \(app.displayName)" : "Mute \(app.displayName)")
                .accessibilityLabel(app.isMuted ? "Unmute \(app.displayName)" : "Mute \(app.displayName)")
                Slider(value: Binding(
                    get: { app.level },
                    set: { mixer.setLevel($0, forBundleID: app.bundleID) }
                ), in: 0...1)
                .accessibilityLabel("\(app.displayName) volume")
                .disabled(!app.isEnabled)
                Text(app.isMuted ? "Muted" : "\(Int((app.level * 100).rounded()))%")
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
            HStack(spacing: 8) {
                Text(app.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Toggle("Control separately", isOn: Binding(
                    get: { app.isEnabled },
                    set: { mixer.setEnabled($0, forBundleID: app.bundleID) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                Button {
                    mixer.removeApp(bundleID: app.bundleID)
                } label: {
                    Image(systemName: "xmark")
                        .smallIconGlyph()
                }
                .glassIconButton()
                .help("Remove \(app.displayName) from the mixer")
                .accessibilityLabel("Remove \(app.displayName) from the mixer")
                Button("Don't control") {
                    mixer.excludeApp(bundleID: app.bundleID)
                }
                .controlSize(.small)
                .help("Never control \(app.displayName) separately. Use this for calling and music-making apps, which can break under per-app volume.")
            }
        }
    }
}

/// A menu of the apps currently running that aren't already in the mixer.
private struct AddAppMenu: View {
    let mixer: PerAppMixer

    var body: some View {
        Menu("Add app…") {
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
        }
        .controlSize(.small)
        .help("Add an app running now to control its volume separately.")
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
