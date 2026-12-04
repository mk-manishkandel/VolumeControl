import SwiftUI
import VolumeControlCore

/// Auto-switching and the output priority list, in the menu panel.
///
/// Collapsed by default: the list is long and only matters when reordering,
/// so the panel shows just the current output until it is opened.
/// Plain system controls in a frosted card — the MenuBarExtra `.window`
/// already is the Liquid Glass panel.
struct DevicePrioritySection: View {
    let priority: DevicePriorityController
    let monitor: OutputDeviceMonitor

    @State private var isExpanded = false

    private var currentUID: String? {
        if case let .ready(device, _) = monitor.state { return device.uid }
        return nil
    }

    private var currentDeviceName: String {
        if case let .ready(device, _) = monitor.state { return device.name }
        return ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // A plain button row, not a DisclosureGroup: the disclosure's
            // label renders its own font and its tap target is only the
            // chevron, so the section looked different and would not open.
            // The whole header row is the button here, and the title uses
            // the same size as every other section header.
            Button {
                isExpanded.toggle()
            } label: {
                HStack {
                    Text("Output priority")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(currentDeviceName)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isExpanded {
                SettingRow(
                    title: "Auto-switch outputs",
                    detail: "Switch to headphones when they connect; fall back when the current output disappears.",
                    isOn: Binding(
                        get: { priority.settings.autoSwitchEnabled },
                        set: { priority.setAutoSwitch($0) }
                    )
                )
                let order = priority.displayOrder(available: monitor.availableDevices)
                if order.isEmpty {
                    Text("No sound outputs seen yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(order, id: \.uid) { device in
                        DevicePriorityRow(
                            device: device,
                            isCurrent: device.uid == currentUID,
                            isAvailable: monitor.availableDevices.contains { $0.uid == device.uid },
                            isFirst: order.first?.uid == device.uid,
                            isLast: order.last?.uid == device.uid,
                            onMoveUp: { priority.moveUp(uid: device.uid) },
                            onMoveDown: { priority.moveDown(uid: device.uid) },
                            onRemove: { priority.remove(uid: device.uid) }
                        )
                    }
                }
                if let status = priority.status {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .frostedCard(cornerRadius: 16)
    }
}

/// One device in the priority list, with up/down buttons and a Current badge.
private struct DevicePriorityRow: View {
    let device: KnownDevice
    let isCurrent: Bool
    let isAvailable: Bool
    let isFirst: Bool
    let isLast: Bool
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: OutputHeader.symbol(for: OutputDevice(id: 0, uid: device.uid, name: device.name, transport: device.transport, hasVolumeControl: false)))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(device.name)
                        .font(.callout)
                        .lineLimit(1)
                    if isCurrent {
                        Text("Current")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor, in: Capsule())
                    }
                }
                Text(isAvailable ? device.transport.displayName : "\(device.transport.displayName) · Disconnected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                onMoveUp()
            } label: {
                Image(systemName: "chevron.up")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 10, height: 10)
            }
            .glassIconButton()
            .disabled(isFirst)
            .help("Move \(device.name) up the priority list")
            Button {
                onMoveDown()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 10, height: 10)
            }
            .glassIconButton()
            .disabled(isLast)
            .help("Move \(device.name) down the priority list")
            Button {
                onRemove()
            } label: {
                Image(systemName: "trash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 10, height: 10)
            }
            .glassIconButton()
            // A connected device is a real output: removing it would
            // only make it reappear at once, so the button is off until
            // the device is disconnected.
            .disabled(isAvailable)
            .help("Remove \(device.name) from the list")
        }
        .opacity(isAvailable ? 1 : 0.6)
    }
}
