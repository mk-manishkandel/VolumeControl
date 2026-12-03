import Observation
import ServiceManagement

/// Starts VolumeControl when you log in, using macOS's own login items.
@MainActor
@Observable
final class LoginItem {
    private(set) var isEnabled = false
    /// Shown under the switch when macOS needs approval or a change failed.
    private(set) var message: String?

    init() {
        refresh()
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refresh()
        } catch {
            refresh()
            message = "Couldn't change this: \(error.localizedDescription)"
        }
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled
        message = status == .requiresApproval
            ? "Approve VolumeControl in System Settings → General → Login Items."
            : nil
    }
}
