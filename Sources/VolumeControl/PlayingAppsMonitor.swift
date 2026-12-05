import AppKit
import Observation
import os
import VolumeControlCore

/// The apps playing sound right now that aren't in the mixer yet, refreshed
/// while the menu is open (see `PerAppMixerSection`).
@MainActor
@Observable
final class PlayingAppsMonitor {
    /// How often the list is refreshed while the menu is open.
    static let refreshInterval: Duration = .seconds(2)
    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "playing-apps")

    private(set) var list = PlayingAppsList()
    var playing: [MixerCandidate] { list.apps }
    private let listing: any AudioProcessListing
    /// Apps whose slider is being dragged: they stay listed until let go.
    @ObservationIgnored private var held: Set<String> = []
    /// The last error logged, so a failure that repeats every refresh is logged once.
    @ObservationIgnored private var lastError: String?

    init(listing: any AudioProcessListing = CoreAudioProcessListing()) {
        self.listing = listing
    }

    func hold(_ bundleID: String) { held.insert(bundleID) }
    func release(_ bundleID: String) { held.remove(bundleID) }

    func refresh(mixer: PerAppMixer) {
        let ownBundleID = Bundle.main.bundleIdentifier
        let inMixer = Set(mixer.apps.map(\.bundleID))
        let excluded = mixer.excludedBundleIDs
        var current: [MixerCandidate] = []
        do throws(AudioDeviceError) {
            current = PlayingApps.suggestions(
                audioProcesses: try listing.audioProcesses(),
                runningApps: RunningAppDiscovery.runningApps(),
                inMixer: inMixer,
                excluded: excluded,
                ownBundleID: ownBundleID
            )
            lastError = nil
        } catch {
            if error.userMessage != lastError {
                Self.logger.error("Couldn't list the apps playing sound: \(error.userMessage, privacy: .public)")
                lastError = error.userMessage
            }
        }
        let removed = inMixer.union(excluded).union(ownBundleID.map { [$0] } ?? [])
        let updated = list.updated(with: current, held: held, removed: removed)
        if updated != list { list = updated }
    }

    /// Refreshes until the task is cancelled, which happens when the menu closes.
    func keepRefreshing(mixer: PerAppMixer) async {
        while !Task.isCancelled {
            refresh(mixer: mixer)
            try? await Task.sleep(for: Self.refreshInterval)
        }
    }
}
