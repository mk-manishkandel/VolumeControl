import AppKit
import Observation
import SwiftUI
import VolumeControlCore

/// The menu bar item and the panel it opens: a standard macOS popover.
///
/// This replaces MenuBarExtra. The MenuBarExtra window is placed by the
/// system, which kept re-asserting its frame after the panel resized —
/// every attempt to pin its top under the menu bar (a resize observer,
/// anchoring after layout) was undone, and the panel ended up floating
/// mid-screen. An NSPopover is different: it is anchored to the status
/// item button by AppKit, and it stays attached to the button when its
/// content grows or shrinks, so expanding a section grows the panel
/// downward and collapsing one shrinks it from the bottom, with the top
/// pinned under the bar. The popover draws its own system panel (Liquid
/// Glass in macOS 26), so MenuContent stays free of glass, as before.
/// The popover shows the usual small arrow pointing at the icon; that is
/// the standard macOS popover look, and it is what keeps it attached.
/// Whether the panel is on screen, for views that should only work while it
/// is (such as the mixer's playing-now refresh). An NSPopover keeps its
/// SwiftUI view alive while closed, so the view can't tell on its own.
@MainActor
@Observable
final class PanelState {
    var isOpen = false
}

@MainActor
final class MenuPopoverController: NSObject, NSPopoverDelegate {
    private let volume: SoftwareVolumeController
    private let iconVisibility: MenuBarIconVisibility
    private let onIconScroll: (Double) -> Void

    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let panelState = PanelState()
    private var scrollMonitor: Any?
    private var globalScrollMonitor: Any?
    private var escapeMonitor: Any?
    private var clickMonitor: Any?

    /// True while the panel is on screen.
    var isOpen: Bool { popover.isShown }

    init(
        monitor: OutputDeviceMonitor,
        volume: SoftwareVolumeController,
        mixer: PerAppMixer,
        priority: DevicePriorityController,
        keys: MediaKeyInterceptor,
        loginItem: LoginItem,
        reporter: ProblemReporter,
        updater: AppUpdater,
        iconVisibility: MenuBarIconVisibility,
        onIconScroll: @escaping (Double) -> Void
    ) {
        self.volume = volume
        self.iconVisibility = iconVisibility
        self.onIconScroll = onIconScroll

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        popover = NSPopover()
        // The panel never grows taller than half the screen the icon is
        // on; beyond that the sections scroll inside (see MenuContent).
        // The menu bar lives on the screen the status item's window is on.
        let screenHeight = statusItem.button?.window?.screen?.visibleFrame.height
            ?? NSScreen.main?.visibleFrame.height ?? 900
        let content = MenuContent(
            monitor: monitor,
            volume: volume,
            mixer: mixer,
            priority: priority,
            keys: keys,
            loginItem: loginItem,
            reporter: reporter,
            updater: updater,
            panelState: panelState,
            panelHeightCap: screenHeight * 0.5
        )
        let hostingController = NSHostingController(rootView: content)
        // The popover follows the panel's ideal size, so it grows and
        // shrinks with the sections. The starting size is the collapsed
        // panel; the first size update corrects it if it differs.
        hostingController.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hostingController
        popover.contentSize = NSSize(width: 304, height: 400)
        popover.behavior = .transient
        popover.animates = true

        super.init()

        popover.delegate = self
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp])
        }
        updateIcon()
        syncIconVisibility()
        observeVolume()
        observeIconVisibility()

        // Scrolling over the icon changes the master volume. A local
        // monitor only sees scrolls macOS delivers to this app, which a
        // menu bar icon often doesn't get while another app is in front, so
        // a global monitor catches the rest. Global monitoring of scrolls
        // works because the app has Accessibility access for the volume
        // keys; without it only the local monitor fires. Both check that
        // the pointer is over the icon, and anything else is left alone.
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.handleIconScroll(event) else { return event }
            return nil
        }
        globalScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated {
                _ = self?.handleIconScroll(event)
            }
        }
        // Esc closes the panel, as before.
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53, self.popover.isShown else { return event }
            self.closePopover()
            return nil
        }
        // A click outside the panel closes it. The popover's `.transient`
        // behaviour is supposed to do this, but a menu bar app is not the
        // active app when its panel opens, so the transient machinery does
        // not always engage — clicking outside did nothing and only the
        // icon itself closed it. This monitor is the safety net: any click
        // that is not inside the panel and not on the icon closes it.
        // (A global monitor only watches; the click still reaches
        // whatever was clicked.)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, self.popover.isShown else { return }
            let location = NSEvent.mouseLocation
            if let panelWindow = self.popover.contentViewController?.view.window,
               panelWindow.frame.contains(location) {
                return
            }
            if let buttonWindow = self.statusItem.button?.window,
               buttonWindow.frame.contains(location) {
                return
            }
            self.closePopover()
        }
    }

    /// Changes the volume when a scroll happens with the pointer over the
    /// menu bar icon. Returns whether it did, so the local monitor can keep
    /// the scroll from going anywhere else.
    private func handleIconScroll(_ event: NSEvent) -> Bool {
        guard statusItem.isVisible,
              let buttonWindow = statusItem.button?.window,
              buttonWindow.frame.contains(NSEvent.mouseLocation)
        else { return false }
        onIconScroll(ScrollStepper.points(
            deltaY: Double(event.scrollingDeltaY),
            isPrecise: event.hasPreciseScrollingDeltas,
            isDirectionInverted: event.isDirectionInvertedFromDevice
        ))
        return true
    }

    /// Removes the event monitors. Called when the app quits.
    func stop() {
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
        if let globalScrollMonitor { NSEvent.removeMonitor(globalScrollMonitor) }
        globalScrollMonitor = nil
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
    }

    /// The icon, drawn like the macOS Sound icon: while VolumeControl
    /// controls the output, the speaker's waves show the level and it is
    /// crossed out when muted. Otherwise it is a plain speaker, since
    /// macOS's own icon shows that device's level.
    private func updateIcon() {
        let image: NSImage?
        switch volume.status {
        case .running where volume.isMuted:
            image = NSImage(systemSymbolName: "speaker.slash.fill", accessibilityDescription: "VolumeControl, muted")
        case .running:
            image = NSImage(systemSymbolName: "speaker.wave.3.fill", variableValue: volume.level, accessibilityDescription: "VolumeControl, \(Int((volume.level * 100).rounded())) percent")
        case .notNeeded, .off, .failed:
            image = NSImage(systemSymbolName: "speaker.fill", accessibilityDescription: "VolumeControl")
        }
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    private func syncIconVisibility() {
        statusItem.isVisible = iconVisibility.isShown
        if !iconVisibility.isShown, popover.isShown {
            closePopover()
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard let button = statusItem.button else { return }
        // A menu bar app is not the active app when its panel opens, and
        // the popover's `.transient` close-on-outside-click only engages
        // reliably while the app is active. Activating first is the
        // standard menu bar trick for this; the click monitor added in
        // init is the safety net on top of it.
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        button.isHighlighted = true
        panelState.isOpen = true
    }

    private func closePopover() {
        popover.performClose(nil)
    }

    // MARK: - NSPopoverDelegate

    nonisolated func popoverDidClose(_ notification: Notification) {
        // Called on the main thread; hop to the actor to touch the button.
        Task { @MainActor [weak self] in
            self?.statusItem.button?.isHighlighted = false
            self?.panelState.isOpen = false
        }
    }

    // MARK: - Observation

    private func observeVolume() {
        withObservationTracking {
            _ = volume.status
            _ = volume.level
            _ = volume.isMuted
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.updateIcon()
                self?.observeVolume()
            }
        }
    }

    private func observeIconVisibility() {
        withObservationTracking {
            _ = iconVisibility.isShown
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.syncIconVisibility()
                self?.observeIconVisibility()
            }
        }
    }
}
