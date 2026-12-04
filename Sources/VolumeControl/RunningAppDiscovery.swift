import AppKit
import VolumeControlCore

/// One app the person can add to the per-app mixer.
struct RunningApp: Identifiable, Equatable {
    let bundleID: String
    let displayName: String
    var id: String { bundleID }
}

/// Finds the apps currently running, and the processes that belong to them,
/// for the per-app mixer.
///
/// `NSWorkspace.runningApplications` lists regular apps, but not their
/// audio helper processes, so helpers are found separately:
/// `NSRunningApplication.runningApplications(withBundleIdentifier:)` does
/// return helper processes for a bundle ID, so each app is looked up with
/// its known helper bundle IDs (see `AppProcessGrouper.helperBundleIDs`).
/// Helpers an app uses that aren't in that list won't be found — the mixer
/// then controls only the part of the app's sound that comes from the
/// processes it did find, and the menu says so.
enum RunningAppDiscovery {
    /// The apps currently running, in the order macOS lists them, excluding
    /// VolumeControl itself and apps with no bundle ID.
    static func runningApps() -> [RunningApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular,
                  let bundleID = app.bundleIdentifier,
                  bundleID != Bundle.main.bundleIdentifier,
                  let name = app.localizedName
            else { return nil }
            return RunningApp(bundleID: bundleID, displayName: name)
        }
    }

    /// Every running process the mixer may need to tap, as bundle IDs and
    /// process IDs: regular apps plus the helper processes of the apps in
    /// `bundleIDs`.
    static func processes(for bundleIDs: [String]) -> [DiscoveredProcess] {
        var processes: [DiscoveredProcess] = NSWorkspace.shared.runningApplications.map {
            DiscoveredProcess(pid: $0.processIdentifier, bundleIdentifier: $0.bundleIdentifier)
        }
        var seen = Set(processes.map(\.pid))
        for bundleID in bundleIDs {
            for helperID in AppProcessGrouper.helperBundleIDs(for: bundleID) {
                for helper in NSRunningApplication.runningApplications(withBundleIdentifier: helperID) {
                    guard !seen.contains(helper.processIdentifier) else { continue }
                    seen.insert(helper.processIdentifier)
                    processes.append(DiscoveredProcess(pid: helper.processIdentifier, bundleIdentifier: helper.bundleIdentifier))
                }
            }
        }
        return processes
    }
}
