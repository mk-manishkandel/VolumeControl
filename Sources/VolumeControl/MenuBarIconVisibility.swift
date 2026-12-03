import Observation
import VolumeControlCore

/// Whether the menu bar icon is shown: while the sound output needs VolumeControl, or
/// after the person opens the app again to reach its settings.
@MainActor
@Observable
final class MenuBarIconVisibility {
    /// Bound to the menu bar item. macOS sets it to false if the person drags the icon away.
    var isShown = false {
        didSet { if !isShown { isRequested = false } }
    }

    private var isRequested = false
    private var lastState: OutputDeviceMonitor.State?

    /// Shows or hides the icon for a new sound output. A request to show it lasts until
    /// the output actually changes.
    func outputChanged(to state: OutputDeviceMonitor.State) {
        if let lastState, lastState != state { isRequested = false }
        lastState = state
        isShown = isRequested || MenuBarIconPolicy.isNeeded(for: state)
    }

    /// Shows the icon even though the output doesn't need it, for example after the
    /// person opens VolumeControl from Applications or Spotlight.
    func request() {
        isRequested = true
        isShown = true
    }
}
