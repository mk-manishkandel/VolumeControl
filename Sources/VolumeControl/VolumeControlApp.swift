import AppKit
import SwiftUI
import VolumeControlCore

@main
struct VolumeControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // No window scenes: the app lives in the menu bar, driven by the
        // AppDelegate, which puts a status item there and opens the panel
        // as a popover (see MenuPopoverController). Settings exists only
        // because a SwiftUI App needs at least one scene.
        Settings {
            EmptyView()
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
    /// Night mode, shared by the master tap and every per-app tap, so mixed
    /// apps get it too.
    private static let audioEffects = AudioEffects()
    let volume = SoftwareVolumeController(
        engine: CoreAudioSoftwareVolumeEngine(effects: audioEffects),
        store: UserDefaultsVolumeStore(),
        preferencesStore: UserDefaultsVolumePreferencesStore(),
        effects: audioEffects
    )
    let mixer = PerAppMixer(
        engine: CoreAudioPerAppVolumeEngine(effects: audioEffects),
        store: UserDefaultsAppVolumeStore()
    )
    let priority = DevicePriorityController(
        store: UserDefaultsDevicePriorityStore(),
        switcher: CoreAudioOutputSwitcher()
    )
    let loginItem = LoginItem()
    /// Sparkle starts checking on its schedule as soon as it is created.
    let updater = AppUpdater()
    let iconVisibility = MenuBarIconVisibility()
    private var popoverController: MenuPopoverController?
    private let hud = VolumeHUD()
    private(set) lazy var keys = MediaKeyInterceptor { [weak self] event, fine in
        self?.handleVolumeKey(event, fine: fine) ?? false
    }
    private(set) lazy var reporter = ProblemReporter(monitor: monitor, volume: volume, keys: keys)
    private var wakeObserver: NSObjectProtocol?
    private var appLaunchObservers: [NSObjectProtocol] = []
    private var mixerRefreshTimer: Timer?

    /// How often to look again for mixed apps' processes. Apps start their
    /// audio helper processes when they first play sound, which sends no
    /// app-launch notification, so a light periodic look catches them.
    private static let mixerRefreshInterval: TimeInterval = 5

    /// Core Audio needs a moment after wake before devices are ready again.
    private static let wakeSettleDelay: Duration = .seconds(1)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // When the mixer starts tapping an app, the master tap must leave
        // that app alone, or it would play twice. Translating a process ID
        // can fail for a process that just quit; those are left out.
        mixer.onTappedProcessesChange = { [weak self] pids in
            guard let self else { return }
            let objectIDs = pids.compactMap { pid in
                try? CoreAudioProcessTranslator.processObjectID(forPID: pid)
            }
            self.volume.setExcludedProcesses(objectIDs)
        }
        // Mixed apps are left out of the master tap, so they follow the master
        // volume, mute and cap through the mixer instead.
        volume.onOutputGainChange = { [mixer] gain in mixer.setMasterGain(gain) }
        monitor.onStateChange = { [volume, mixer, priority, monitor, iconVisibility] state in
            volume.update(for: state)
            iconVisibility.outputChanged(to: state)
            if case let .ready(device, .software) = state {
                mixer.updateOutput(uid: device.uid)
            } else {
                mixer.updateOutput(uid: nil)
            }
            if case let .ready(device, _) = state {
                priority.noteDevices(monitor.availableDevices, currentUID: device.uid)
            } else {
                priority.noteDevices(monitor.availableDevices, currentUID: nil)
            }
        }
        showIconOnFirstLaunch()
        popoverController = MenuPopoverController(
            monitor: monitor,
            volume: volume,
            mixer: mixer,
            priority: priority,
            keys: keys,
            loginItem: loginItem,
            reporter: reporter,
            updater: updater,
            iconVisibility: iconVisibility,
            onIconScroll: { [weak self] delta in self?.handleIconScroll(delta) }
        )
        monitor.start()
        startRefreshingMixer()
        keys.start()
        // For checking the panel's layout in screenshots during development:
        // `open VolumeControl.app --args --show-menu` opens it after launch.
        if ProcessInfo.processInfo.arguments.contains("--show-menu") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.popoverController?.showPopover()
            }
        }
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
        popoverController?.stop()
        stopRefreshingMixer()
        keys.stop()
        mixer.shutdown()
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
            mixer.restart()
        }
    }

    /// Finds the mixed apps' processes now, when any app opens or quits, and
    /// every few seconds, so per-app volumes apply without opening the menu.
    private func startRefreshingMixer() {
        refreshMixerProcesses()
        let center = NSWorkspace.shared.notificationCenter
        appLaunchObservers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
            .map { name in
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refreshMixerProcesses() }
                }
            }
        mixerRefreshTimer = Timer.scheduledTimer(withTimeInterval: Self.mixerRefreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMixerProcesses() }
        }
    }

    private func stopRefreshingMixer() {
        appLaunchObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        appLaunchObservers = []
        mixerRefreshTimer?.invalidate()
        mixerRefreshTimer = nil
    }

    /// Nothing to do while no app is in the mixer. Otherwise the mixer only
    /// rebuilds taps whose processes or output actually changed.
    private func refreshMixerProcesses() {
        guard mixer.isActive else { return }
        mixer.refreshRunningProcesses(RunningAppDiscovery.processes())
    }

    /// Returns true when the key was handled here, so macOS doesn't also act on it.
    private func handleVolumeKey(_ event: MediaKeyEvent, fine: Bool) -> Bool {
        guard volume.handlesVolumeKeys else { return false }
        // Releases don't reach here: MediaKeyPairing hides a release only
        // when its press was hidden. This guard is a safety net.
        guard event.isDown else { return true }
        // Holding mute would otherwise toggle it on and off repeatedly.
        guard !(event.key == .mute && event.isRepeat) else { return true }

        volume.press(event.key, fine: fine)
        showHUDIfMenuClosed()
        return true
    }

    /// Scrolling over the menu bar icon changes the volume by the configured
    /// step, with the same on-screen display as the volume keys.
    func handleIconScroll(_ deltaY: Double) {
        guard volume.scroll(by: deltaY) else { return }
        showHUDIfMenuClosed()
    }

    /// With the menu panel open, its slider already shows the change.
    private func showHUDIfMenuClosed() {
        if popoverController?.isOpen == true { return }
        if case let .running(deviceName) = volume.status {
            hud.show(deviceName: deviceName, level: volume.level, isMuted: volume.isMuted)
        }
    }
}
