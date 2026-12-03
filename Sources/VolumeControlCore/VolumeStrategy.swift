/// How the app controls the volume of an output device.
public enum VolumeMethod: Sendable, Equatable {
    /// macOS already controls this device; the app stays out of the way.
    case system
    /// The app lowers the sound on the Mac before it reaches the device.
    case software

    public var displayName: String {
        switch self {
        case .system: "System"
        case .software: "Software"
        }
    }
}

/// Picks the volume method for a device. DDC will be added here later.
public enum VolumeStrategy {
    public static func method(for device: OutputDevice) -> VolumeMethod {
        device.hasVolumeControl ? .system : .software
    }
}
