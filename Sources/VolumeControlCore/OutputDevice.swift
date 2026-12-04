import CoreAudio

/// How a sound output is connected to the Mac.
public enum AudioTransport: Codable, Sendable, Equatable {
    case builtIn, hdmi, displayPort, usb, bluetooth, airPlay, thunderbolt, virtual, aggregate, other

    /// Maps Core Audio's `kAudioDevicePropertyTransportType` value.
    public init(coreAudioCode: UInt32) {
        switch coreAudioCode {
        case kAudioDeviceTransportTypeBuiltIn: self = .builtIn
        case kAudioDeviceTransportTypeHDMI: self = .hdmi
        case kAudioDeviceTransportTypeDisplayPort: self = .displayPort
        case kAudioDeviceTransportTypeUSB: self = .usb
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: self = .bluetooth
        case kAudioDeviceTransportTypeAirPlay: self = .airPlay
        case kAudioDeviceTransportTypeThunderbolt: self = .thunderbolt
        case kAudioDeviceTransportTypeVirtual: self = .virtual
        case kAudioDeviceTransportTypeAggregate: self = .aggregate
        default: self = .other
        }
    }

    public var displayName: String {
        switch self {
        case .builtIn: "Built-in"
        case .hdmi: "HDMI"
        case .displayPort: "DisplayPort"
        case .usb: "USB"
        case .bluetooth: "Bluetooth"
        case .airPlay: "AirPlay"
        case .thunderbolt: "Thunderbolt"
        case .virtual: "Virtual"
        case .aggregate: "Aggregate"
        case .other: "Other"
        }
    }
}

/// A sound output device, as read from Core Audio at one moment.
public struct OutputDevice: Sendable, Equatable {
    /// Core Audio's id for the device; changes when the device reconnects.
    public let id: UInt32
    /// Stable id for the device; use it to remember per-device settings.
    public let uid: String
    public let name: String
    public let transport: AudioTransport
    /// Whether macOS can change this device's volume itself.
    public let hasVolumeControl: Bool

    public init(id: UInt32, uid: String, name: String, transport: AudioTransport, hasVolumeControl: Bool) {
        self.id = id
        self.uid = uid
        self.name = name
        self.transport = transport
        self.hasVolumeControl = hasVolumeControl
    }
}

extension OutputDevice {
    /// Whether this looks like a TV rather than a monitor, going by its name: TVs usually
    /// report names such as "LG TV". Only used to pick an icon and wording.
    public var isLikelyTV: Bool {
        name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .contains { $0.uppercased() == "TV" }
    }
}
