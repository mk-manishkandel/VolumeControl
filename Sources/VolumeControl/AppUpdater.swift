import AppKit
import Observation
import os
import Sparkle

/// Automatic updates through Sparkle: checks the appcast published with each
/// GitHub release (`SUFeedURL` in Info.plist), and only installs an update
/// whose EdDSA signature matches the public key in Info.plist
/// (`SUPublicEDKey`), so nobody else can push an update to this app.
///
/// Sparkle draws its own standard update windows. The person decides whether
/// to install each update; checking can be turned off in Settings.
@MainActor
@Observable
final class AppUpdater {
    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "updates")

    /// Nil when updates aren't set up, for example in a `swift run` build
    /// that has no Info.plist feed or key.
    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    /// Kept here because Sparkle holds its delegates weakly.
    @ObservationIgnored private let userDriverDelegate = UpdateWindowPresenter()

    /// Mirrors Sparkle's setting, so the Settings switch redraws when it changes.
    private(set) var automaticallyChecks: Bool

    /// Whether this build can check for updates at all.
    var isAvailable: Bool { controller != nil }

    init(bundle: Bundle = .main) {
        guard Self.isConfigured(bundle) else {
            Self.logger.notice("Updates are off: this build has no update feed or signing key")
            controller = nil
            automaticallyChecks = false
            return
        }
        let controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: userDriverDelegate
        )
        self.controller = controller
        automaticallyChecks = controller.updater.automaticallyChecksForUpdates
    }

    /// Checks now and shows the result, including "you're up to date".
    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    func setAutomaticallyChecks(_ isOn: Bool) {
        guard let controller else { return }
        controller.updater.automaticallyChecksForUpdates = isOn
        automaticallyChecks = isOn
    }

    /// Both the feed and the public key must be present, or Sparkle would
    /// show a configuration error to the person on launch.
    private static func isConfigured(_ bundle: Bundle) -> Bool {
        let feed = bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String
        let key = bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        return !(feed ?? "").isEmpty && !(key ?? "").isEmpty
    }
}

/// Brings Sparkle's update window to the front. VolumeControl has no Dock
/// icon and is never the active app on its own, so without this a scheduled
/// update window could open behind other windows and go unseen. Gentle
/// reminders are Sparkle's way for background apps to say they handle this.
@MainActor
private final class UpdateWindowPresenter: NSObject, @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        guard handleShowingUpdate else { return }
        NSApp.activate(ignoringOtherApps: true)
    }
}
