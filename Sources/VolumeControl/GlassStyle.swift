import SwiftUI

/// Liquid Glass on macOS 26 and later, with the closest older look on macOS 15.
///
/// Apple's rules, from the Human Interface Guidelines and "Applying Liquid
/// Glass to custom views" (developer.apple.com):
/// - Glass is only for the navigation/control layer floating above content,
///   never for the content layer itself.
/// - Never glass on glass, and never mix `.regular` and `.clear` — `.regular`
///   everywhere here.
/// - Standard components (Slider, Toggle, Button, MenuBarExtra `.window`,
///   popover) get Liquid Glass automatically when built with the macOS 26
///   SDK. Do not draw custom glass, a manual border, a manual shadow, a
///   manual corner radius or a custom gradient over them.
/// - For custom views only, use `.glassEffect(.regular, in:)` — the shape
///   and tint are parameters of that API, not manual effects — and apply it
///   after layout. Elements sitting on glass are set apart by a plain fill,
///   never by a second glass layer. That is what `frostedCard` is.
///
/// So `glassPanel` is only for the app's own custom transparent panels
/// (About, dialogs, the volume display capsule). The menu panel and the info
/// popover are system panels and use no glass at all in this file.
/// A thin line between rows inside a frosted card. A plain fill, not a
/// system Divider, so it matches the cards' own translucent fill.
struct HairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(.primary.opacity(0.12))
            .frame(height: 0.5)
    }
}

/// Side of the glyph box in a small secondary icon button.
private let smallIconGlyphSize: CGFloat = 12

extension View {
    /// One Liquid Glass surface for a custom panel, as in Apple's docs:
    /// `.glassEffect(.regular, in: .rect(cornerRadius: 16))`. No manual
    /// shadow, border or stroke — glassEffect draws its own edge and shadow.
    @ViewBuilder
    func glassPanel(cornerRadius: CGFloat = 16) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: .rect(cornerRadius: cornerRadius, style: .continuous))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    /// An inner section on top of a glass panel: one translucent fill, no stroke.
    /// A stroke here is a second border style competing with the glass panel's
    /// own edge, which is what made the UI look double-bordered. The sections
    /// are separated by their fill and spacing alone, all at the same radius.
    @ViewBuilder
    func frostedCard(cornerRadius: CGFloat = 16) -> some View {
        background {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.primary.opacity(0.08))
        }
    }

    /// A glass capsule, like the macOS 26 volume display.
    /// No manual shadow here either, for the same corner reason as `glassPanel`.
    @ViewBuilder
    func glassCapsule() -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: .capsule)
        } else {
            background(.regularMaterial, in: Capsule())
        }
    }

    /// A tinted glass circle, for the device icon in the menu header.
    @ViewBuilder
    func glassTintedCircle(tint: Color) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular.tint(tint.opacity(0.6)), in: .circle)
        } else {
            background(tint.gradient, in: Circle())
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

    /// The glyph of a small secondary icon button (info, move, remove), so
    /// every one of them is the same size inside `glassIconButton`.
    func smallIconGlyph() -> some View {
        font(.caption)
            .foregroundStyle(.secondary)
            .frame(width: smallIconGlyphSize, height: smallIconGlyphSize)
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
