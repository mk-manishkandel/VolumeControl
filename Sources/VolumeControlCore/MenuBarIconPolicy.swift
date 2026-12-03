/// Decides when VolumeControl needs a menu bar icon. For speakers macOS controls itself,
/// the macOS Sound icon is enough, so VolumeControl stays out of the menu bar.
public enum MenuBarIconPolicy {
    public static func isNeeded(for state: OutputDeviceMonitor.State) -> Bool {
        switch state {
        case .ready(_, .software), .failed: true
        case .ready(_, .system), .noOutput, .idle: false
        }
    }
}
