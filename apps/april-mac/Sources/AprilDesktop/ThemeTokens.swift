import AppKit
import SwiftUI

// MARK: - Palette

/// The single token source. Colors are dynamic `NSColor`s, so AppKit-backed
/// views (NSTextView, NSVisualEffectView) and SwiftUI resolve the same value
/// when the appearance flips — no theme object to thread through the tree.
enum Theme {
    static let canvas = adaptive(0xFFFFFF, 0x000000)
    static let sidebar = adaptive(0xF7F7F8, 0x1C1E22)
    static let card = adaptive(0xFFFFFF, 0x1C1E22)
    static let hover = adaptive(0xF0F0F2, 0x26262A)
    static let pill = adaptive(0xF4F4F5, 0x141416)
    static let hairline = adaptive(0xE4E4E7, 0x26262A)
    /// 3:1 against both the field fill and the card, per WCAG 1.4.11.
    static let inputBorder = adaptive(0x878792, 0x70707A)
    static let ink = adaptive(0x09090B, 0xFAFAFA)
    static let bodyText = adaptive(0x3F3F46, 0xC9C9CE)
    static let muted = adaptive(0x52525B, 0xA1A1AA)

    /// The only hue in the system: amethyst. #7B3FA0 clears AA as text on
    /// white; #B98FE8 is the same stone under black.
    static let accent = adaptive(0x7B3FA0, 0xB98FE8)
    static let onAccent = adaptive(0xFFFFFF, 0x09090B)

    static var accentSoft: Color { accent.opacity(0.12) }

    private static func adaptive(
        _ light: UInt32,
        _ dark: UInt32,
        lightAlpha: CGFloat = 1,
        darkAlpha: CGFloat = 1
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(rgb: isDark ? dark : light)
                .withAlphaComponent(isDark ? darkAlpha : lightAlpha)
        })
    }
}

/// shadcn semantic roles over the palette. Components use these names, never
/// raw hues; the palette can be swapped without touching a control.
extension Theme {
    static var primary: Color { accent }
    static var primaryForeground: Color { onAccent }
    static var border: Color { hairline }
    /// Full accent so the 2pt focus ring clears the 3:1 non-text bar on both
    /// appearances; at 50% it measured 2.3:1 light / 2.6:1 dark.
    static var ring: Color { accent }

    /// Glass tokens: a low white lift, a stronger active lift, one crisp edge
    /// and a soft specular. All respect light/dark through `adaptive`.
    static var glassTint: Color {
        adaptive(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.12, darkAlpha: 0.06)
    }
    static var glassActive: Color {
        adaptive(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.72, darkAlpha: 0.14)
    }
    static var glassBorder: Color {
        adaptive(0x000000, 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.14)
    }
    static var glassHighlight: Color { Color.white.opacity(0.28) }
    static var glassShadow: Color { Color.black.opacity(0.22) }

    /// The one tint allowed on panel glass: a neutral charcoal that keeps the
    /// lens smoky without hiding the backdrop.
    static var glassCharcoal: Color {
        adaptive(0x16171A, 0x16171A, lightAlpha: 0.15, darkAlpha: 0.75)
    }
}

enum Radius {
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
}

/// shadcn control heights (36 / 32 / 28) mapped to points.
enum Control {
    static let md: CGFloat = 36
    static let sm: CGFloat = 32
    static let xs: CGFloat = 28
    static let icon: CGFloat = 16
}

/// The title band above the workspace. The sidebar header is the same height,
/// so their hairlines land on one line across the window.
enum TitleBand {
    static let height: CGFloat = 64
}

/// Role-based scale. Nothing below 12pt; icon glyphs size themselves from
/// `Control.icon` or explicitly.
enum Typeface {
    static let display = Font.system(size: 32, weight: .regular, design: .serif)
    static let title = Font.system(size: 22, weight: .regular, design: .serif)
    static let assistantHeading = Font.system(size: 26, weight: .semibold, design: .serif)
    static let assistantSubheading = Font.system(size: 22, weight: .medium, design: .serif)
    static let h3 = Font.system(size: 18, weight: .semibold, design: .default)
    static let prose = Font.system(size: 17, weight: .regular, design: .serif)
    static let prompt = Font.system(size: 16, weight: .regular, design: .default)
    static let ui = Font.system(size: 15, weight: .regular, design: .default)
    static let uiMedium = Font.system(size: 15, weight: .medium, design: .default)
    static let micro = Font.system(size: 13, weight: .medium, design: .default)
    static let mono = Font.system(size: 14, weight: .regular, design: .monospaced)
    static let meta = Font.system(size: 13, weight: .regular, design: .monospaced)
    static let metaMedium = Font.system(size: 13, weight: .medium, design: .monospaced)
    static let metaStrong = Font.system(size: 13, weight: .semibold, design: .monospaced)

    static let proseLineSpacing: CGFloat = 8
    static let monoLineSpacing: CGFloat = 5

    /// Guard rail for the debug self-check: no text role under 12pt.
    static let textSizes: [CGFloat] = [32, 26, 22, 18, 17, 16, 15, 14, 13]
}

enum Motion {
    static let layout = Animation.spring(response: 0.34, dampingFraction: 0.88, blendDuration: 0.1)
    static let overlay = Animation.spring(response: 0.26, dampingFraction: 0.84)
    static let fade = Animation.easeOut(duration: 0.15)
    static let tab = Animation.spring(response: 0.22, dampingFraction: 0.9)

    /// Returns nil under Reduce Motion so the state change is instant.
    static func enabled(_ animation: Animation, reduce: Bool) -> Animation? {
        reduce ? nil : animation
    }
}

// MARK: - Shared chrome

extension View {
    func hairlineBottom() -> some View {
        overlay(alignment: .bottom) {
            Separator()
        }
    }

    /// shadcn `Input`: 36pt tall, 12pt padding, hairline border, 3pt ring.
    func fieldStyle(height: CGFloat = Control.md) -> some View {
        self
            .padding(.horizontal, 12)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .fill(Theme.pill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .strokeBorder(Theme.inputBorder, lineWidth: 1)
            )
    }
}

/// Visible keyboard focus for plain buttons and rows.
struct FocusRingModifier: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .strokeBorder(Theme.ring, lineWidth: 2)
                        .padding(-3)
                }
            }
    }
}

extension View {
    func focusRing() -> some View { modifier(FocusRingModifier()) }

    /// Keeps a plain text action's pointer target at the 24pt minimum without
    /// changing its visual weight (WCAG 2.5.8).
    func actionTarget() -> some View {
        frame(minHeight: 24).contentShape(Rectangle())
    }
}

/// The 0.96 press on every interactive control.
struct TactileButtonStyle: ButtonStyle {
    var radius: CGFloat = Radius.sm

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
    }
}

/// One grey icon button used across the dock, composer and cards.
struct ChromeIconButton: View {
    let system: String
    var help: String = ""
    var active: Bool = false
    var size: CGFloat = Control.sm
    let action: () -> Void

    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: Control.icon, weight: .medium))
                .foregroundStyle(active ? Theme.ink : Theme.bodyText)
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(active ? Theme.hover : (hovering ? Theme.hover.opacity(0.7) : .clear))
                )
                .overlay {
                    if focused {
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .strokeBorder(Theme.ring, lineWidth: 2)
                            .padding(-3)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle())
        .focused($focused)
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: hovering)
        .animation(Motion.fade, value: active)
        .help(help)
        .accessibilityLabel(help.isEmpty ? system : help)
    }
}

/// Section label used above every list and panel.
struct MicroLabel: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(Typeface.micro)
            .tracking(0.4)
            .foregroundStyle(Theme.muted)
    }
}

/// Keyboard keycap, shadcn `Kbd` at 12pt.
struct Kbd: View {
    let keys: String

    var body: some View {
        Text(keys)
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 22)
            .background(
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .fill(Theme.pill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 0.5)
            )
    }
}

// MARK: - Status dot

/// A static filled dot. It used to pulse on a `repeatForever` SwiftUI
/// animation, which forced the window to redraw every frame just to recompute
/// AppKit's draggable region (~40% CPU while idle in live mode). State is
/// carried by the label beside it; the dot is a quiet marker.
struct StatusDot: View {
    var color: Color = Theme.accent
    var size: CGFloat = 6

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - Hex helper

extension NSColor {
    convenience init(rgb: UInt32) {
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    /// For fixtures and one-off swatches that do not need dynamic values.
    init(hex: UInt32) {
        self.init(nsColor: NSColor(rgb: hex))
    }
}
