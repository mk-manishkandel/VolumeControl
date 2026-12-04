import SwiftUI
import VolumeControlCore

/// The current sound output: an icon for the kind of device, its name, and who controls its volume.
struct OutputHeader: View {
    let state: OutputDeviceMonitor.State
    let softwareVolumeOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(tint.gradient, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(isFailed ? .red : .secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var isFailed: Bool {
        if case .failed = state { return true }
        return false
    }

    private var title: String {
        switch state {
        case .idle: "Checking sound output…"
        case .noOutput: "No sound output"
        case let .ready(device, _): device.name
        case .failed: "Sound output unavailable"
        }
    }

    private var subtitle: String {
        switch state {
        case .idle, .noOutput: "Sound output"
        case let .ready(device, .system): "\(device.transport.displayName) · Volume set by macOS"
        case let .ready(device, .software):
            softwareVolumeOn
                ? "\(device.transport.displayName) · Volume set by VolumeControl"
                : "\(device.transport.displayName) · Full volume, set it on the \(device.isLikelyTV ? "TV" : "display")"
        case let .failed(message): message
        }
    }

    private var symbol: String {
        guard case let .ready(device, _) = state else { return "speaker.wave.2.fill" }
        return Self.symbol(for: device)
    }

    private var tint: Color {
        switch state {
        case .ready: .accentColor
        case .failed: .red
        case .idle, .noOutput: .gray
        }
    }

    static func symbol(for device: OutputDevice) -> String {
        switch device.transport {
        case .hdmi, .displayPort: device.isLikelyTV ? "tv" : "display"
        case .builtIn: "laptopcomputer"
        case .bluetooth: "headphones"
        case .airPlay: "airplay.audio"
        case .usb, .thunderbolt: "hifispeaker.fill"
        case .virtual, .aggregate, .other: "speaker.wave.2.fill"
        }
    }
}
