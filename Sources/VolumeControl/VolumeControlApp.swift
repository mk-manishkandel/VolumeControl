import AppKit
import SwiftUI
import VolumeControlCore

@main
struct VolumeControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        @Bindable var iconVisibility = appDelegate.iconVisibility
        MenuBarExtra(isInserted: $iconVisibility.isShown) {
            MenuContent(
                monitor: appDelegate.monitor,
                volume: appDelegate.volume,
                keys: appDelegate.keys,
                loginItem: appDelegate.loginItem,
                reporter: appDelegate.reporter
            )
            .background(WindowReader { [menuWindow = appDelegate.menuWindow] in menuWindow.attach($0) })
        } label: {
            MenuBarIcon(volume: appDelegate.volume)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The menu bar icon, drawn like the macOS Sound icon: while VolumeControl controls the
/// output, the speaker's waves show the level and it is crossed out when muted.
/// Otherwise it is a plain speaker, since macOS's own icon shows that device's level.
private struct MenuBarIcon: View {
    let volume: SoftwareVolumeController

    var body: some View {
        switch volume.status {
        case .running where volume.isMuted:
            Image(systemName: "speaker.slash.fill")
                .accessibilityLabel("VolumeControl, muted")
        case .running:
            Image(systemName: "speaker.wave.3.fill", variableValue: volume.level)
                .accessibilityLabel("VolumeControl, \(Int((volume.level * 100).rounded())) percent")
        case .notNeeded, .off, .failed:
            Image(systemName: "speaker.fill")
                .accessibilityLabel("VolumeControl")
        }
    }
}

/// Starts watching the sound output as soon as the app launches, runs software volume
/// whenever the output needs it, and takes over the volume keys while it runs.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let monitor = OutputDeviceMonitor(
        reader: CoreAudioDeviceReader(),
        notifier: CoreAudioOutputChangeNotifier()
    )
    let volume = SoftwareVolumeController(
        engine: CoreAudioSoftwareVolumeEngine(),
        store: UserDefaultsVolumeStore()
    )
    let loginItem = LoginItem()
    let iconVisibility = MenuBarIconVisibility()
    let menuWindow = MenuWindowTracker()
    private let hud = VolumeHUD()
    private(set) lazy var keys = MediaKeyInterceptor { [weak self] event, fine in
        self?.handleVolumeKey(event, fine: fine) ?? false
    }
    private(set) lazy var reporter = ProblemReporter(monitor: monitor, volume: volume, keys: keys)
    private var wakeObserver: NSObjectProtocol?

    /// Core Audio needs a moment after wake before devices are ready again.
    private static let wakeSettleDelay: Duration = .seconds(1)

    func applicationDidFinishLaunching(_ notification: Notification) {
        monitor.onStateChange = { [volume, iconVisibility] state in
            volume.update(for: state)
            iconVisibility.outputChanged(to: state)
        }
        showIconOnFirstLaunch()
        menuWindow.startClosingOnEscape()
        monitor.start()
        keys.start()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleWake() }
        }
        // Wait for the menu bar icon to appear before asking about a crash.
        DispatchQueue.main.async { [weak self] in self?.reporter.checkForCrashSinceLastLaunch() }
    }

    /// The icon is hidden while macOS controls the volume, so opening the app again
    /// (from Applications or Spotlight) is how to reach its menu.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        iconVisibility.request()
        return false
    }

    /// Show the icon the first time, so a new user sees that VolumeControl is running.
    private func showIconOnFirstLaunch() {
        let key = "hasLaunchedBefore"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        iconVisibility.request()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        menuWindow.stop()
        keys.stop()
        volume.shutdown()
        monitor.stop()
    }

    /// After sleep the output may have changed or reset: read it again, then rebuild
    /// software volume for it.
    private func handleWake() {
        Task { [weak self] in
            try? await Task.sleep(for: Self.wakeSettleDelay)
            guard let self else { return }
            monitor.refresh()
            volume.restartEngine()
        }
    }

    /// Returns true when the key was handled here, so macOS doesn't also act on it.
    private func handleVolumeKey(_ event: MediaKeyEvent, fine: Bool) -> Bool {
        guard volume.handlesVolumeKeys else { return false }
        // Act on presses only; releases are hidden from macOS too.
        guard event.isDown else { return true }
        // Holding mute would otherwise toggle it on and off repeatedly.
        guard !(event.key == .mute && event.isRepeat) else { return true }

        volume.press(event.key, fine: fine)
        // With the menu panel open, its slider already shows the change.
        if !menuWindow.isOpen, case let .running(deviceName) = volume.status {
            hud.show(deviceName: deviceName, level: volume.level, isMuted: volume.isMuted)
        }
        return true
    }
}
