import SwiftUI

/// Liquid Glass on macOS 26 and later, with the closest older look on macOS 15.
extension View {
    /// A glass card with rounded corners, for floating panels such as the volume display.
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
        }
    }

    /// A glass capsule, like the macOS 26 volume display.
    @ViewBuilder
    func glassCapsule() -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: .capsule)
        } else {
            background(.regularMaterial, in: Capsule())
        }
    }

    /// A round glass button that reacts to the pointer, for icon-only buttons.
    @ViewBuilder
    func glassIconButton() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.plain)
                .padding(5)
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            buttonStyle(.plain)
                .padding(5)
                .background(.regularMaterial, in: Circle())
        }
    }

    /// A glass text button.
    @ViewBuilder
    func glassButton() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}
