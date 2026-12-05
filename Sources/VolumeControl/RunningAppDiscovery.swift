import AppKit
import os
import VolumeControlCore

/// Finds the apps currently running, and the processes that belong to them,
/// for the per-app mixer.
///
/// `NSWorkspace.runningApplications` lists regular apps but misses many of
/// their helper processes — including the ones that actually play sound,
/// such as Chrome's audio service. So the processes to tap also come from
/// Core Audio's own list of audio clients, which has every process that
/// plays sound, with its bundle ID (see `DiscoveredProcess.merging`).
@MainActor
enum RunningAppDiscovery {
    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "per-app")

    /// The apps currently running, in the order macOS lists them, excluding
    /// VolumeControl itself and apps with no bundle ID.
    static func runningApps() -> [MixerCandidate] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular,
                  let bundleID = app.bundleIdentifier,
                  bundleID != Bundle.main.bundleIdentifier,
                  let name = app.localizedName
            else { return nil }
            return MixerCandidate(bundleID: bundleID, displayName: name)
        }
    }

    /// Every running process the mixer may need to tap: running apps and
    /// their helpers from AppKit, plus every audio process Core Audio knows.
    /// If Core Audio's list can't be read, AppKit's list is used alone, and
    /// apps whose sound comes from a missed helper stay at master volume.
    static func processes() -> [DiscoveredProcess] {
        let workspace = NSWorkspace.shared.runningApplications.map {
            DiscoveredProcess(pid: $0.processIdentifier, bundleIdentifier: $0.bundleIdentifier)
        }
        do throws(AudioDeviceError) {
            return DiscoveredProcess.merging(workspace: workspace, audio: try CoreAudioProcessListing().audioProcesses())
        } catch {
            logger.error("Couldn't list audio processes, using running apps only: \(error.userMessage, privacy: .public)")
            return workspace
        }
    }
}

extension PerAppMixer {
    /// Adds a running app and taps it right away. Refreshes with the processes
    /// of every app in the mixer, not just the new one — refreshing with only
    /// the new app would drop the other apps' taps.
    func addRunningApp(_ app: MixerCandidate, level: Double = 1, isMuted: Bool = false) {
        addApp(bundleID: app.bundleID, displayName: app.displayName, level: level, isMuted: isMuted)
        refreshRunningProcesses(RunningAppDiscovery.processes())
    }
}
