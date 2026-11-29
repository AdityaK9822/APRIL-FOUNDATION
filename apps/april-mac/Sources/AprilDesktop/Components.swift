import AppKit
import SwiftUI

// MARK: - Glass (macOS vibrancy)

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
    }
}

@available(macOS 26.0, *)
private func nativeGlassStyle(tint: Color?, interactive: Bool) -> Glass {
    var glass = Glass.regular
    if let tint { glass = glass.tint(tint) }
    if interactive { glass = glass.interactive() }
    return glass
}

/// Liquid Glass on macOS 26 (real refraction/lensing); no-op below it.
extension View {
    @ViewBuilder
    func nativeGlass<S: Shape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(nativeGlassStyle(tint: tint, interactive: interactive), in: shape)
        } else {
            self
        }
    }
}

struct GlassSurfaceModifier: ViewModifier {
    let shape: AnyShape
    var material: NSVisualEffectView.Material = .popover
    var blendingMode: NSVisualEffectView.BlendingMode = .withinWindow
    var emphasized: Bool = false
    var castsShadow: Bool = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !reduceTransparency {
            content
                .glassEffect(
                    nativeGlassStyle(tint: emphasized ? Theme.glassActive : nil, interactive: false),
                    in: shape
                )
                .shadow(
                    color: castsShadow ? Theme.glassShadow : .clear,
                    radius: castsShadow ? 24 : 0,
                    y: castsShadow ? 12 : 0
                )
        } else {
            content
                .background {
                    ZStack {
                        if reduceTransparency {
                            shape.fill(Theme.card)
                        } else {
                            VisualEffectView(material: material, blendingMode: blendingMode)
                            shape.fill(emphasized ? Theme.glassActive : Theme.glassTint)
                            shape.fill(
                                LinearGradient(
                                    colors: [
                                        Theme.glassHighlight.opacity(emphasized ? 0.16 : 0.07),
                                        .clear
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }
                    }
                    .clipShape(shape)
                }
                .overlay {
                    shape.stroke(Theme.glassBorder, lineWidth: 0.6)
                }
                .overlay {
                    // One specular edge, top only; the sides stay quiet.
                    shape.stroke(
                        LinearGradient(
                            colors: [Theme.glassHighlight.opacity(0.55), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                }
                .shadow(
                    color: castsShadow ? Theme.glassShadow : .clear,
                    radius: castsShadow ? 24 : 0,
                    y: castsShadow ? 12 : 0
                )
        }
    }
}

extension View {
    func glassSurface(
        radius: CGFloat = Radius.md,
        material: NSVisualEffectView.Material = .popover,
        blendingMode: NSVisualEffectView.BlendingMode = .withinWindow,
        emphasized: Bool = false,
        castsShadow: Bool = false
    ) -> some View {
        modifier(
            GlassSurfaceModifier(
                shape: AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous)),
                material: material,
                blendingMode: blendingMode,
                emphasized: emphasized,
                castsShadow: castsShadow
            )
        )
    }

    func glassCapsule(
        material: NSVisualEffectView.Material = .popover,
        blendingMode: NSVisualEffectView.BlendingMode = .withinWindow,
        emphasized: Bool = false,
        castsShadow: Bool = false
    ) -> some View {
        modifier(
            GlassSurfaceModifier(
                shape: AnyShape(Capsule()),
                material: material,
                blendingMode: blendingMode,
                emphasized: emphasized,
                castsShadow: castsShadow
            )
        )
    }
}

/// Full-bleed glass for sidebars, source rails and the dock. The native
/// material supplies the frost; the tint is only a thin white lift, so the
/// workspace stays visible through it.
struct GlassPanelBackground: View {
    var material: NSVisualEffectView.Material = .underWindowBackground
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    var body: some View {
        if #available(macOS 26.0, *), !reduceTransparency {
            Rectangle()
                .fill(.clear)
                .background(Theme.glassCharcoal)
                .glassEffect(.clear, in: Rectangle())
        } else if reduceTransparency {
            Theme.sidebar
        } else {
            ZStack {
                VisualEffectView(material: material, blendingMode: .withinWindow)
                Theme.glassCharcoal
                LinearGradient(
                    colors: [Theme.glassHighlight.opacity(0.06), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }
}

struct GlassPanelModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !reduceTransparency {
            content
                .background(Theme.glassCharcoal)
                .glassEffect(.clear, in: Rectangle())
        } else {
            content.background(GlassPanelBackground())
        }
    }
}

extension View {
    /// Full-bleed Liquid Glass for sidebars, rails and the dock.
    func glassPanel() -> some View {
        modifier(GlassPanelModifier())
    }
}

/// Full-window glass for sheets and borderless panels. `behindWindow` samples
/// what is behind the window, so the window itself must be transparent.
struct GlassWindowBackground: View {
    var material: NSVisualEffectView.Material = .underWindowBackground
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency {
            Theme.canvas
        } else {
            VisualEffectView(material: material, blendingMode: .behindWindow)
                .ignoresSafeArea()
        }
    }
}

// MARK: - Button (ported from shadcn `button`)

enum AprilButtonVariant {
    case primary, secondary, outline, ghost, link
}

enum AprilButtonSize {
    case xs, sm, md

    var height: CGFloat {
        switch self {
        case .xs: Control.xs
        case .sm: Control.sm
        case .md: Control.md
        }
    }

    var padding: CGFloat {
        switch self {
        case .xs: 8
        case .sm: 12
        case .md: 16
        }
    }

    var font: Font {
        switch self {
        case .xs: Typeface.micro
        case .sm, .md: Typeface.uiMedium
        }
    }

    var iconSize: CGFloat { self == .xs ? 12 : Control.icon }
}

/// shadcn's button anatomy: variant + size, 36/32/28pt tall, 16pt icon,
/// 3pt focus ring at 50%, disabled at 50%.
struct AprilButton: View {
    var variant: AprilButtonVariant = .primary
    var size: AprilButtonSize = .md
    var title: String?
    var systemImage: String?
    var isDisabled: Bool = false
    let action: () -> Void

    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: size.iconSize, weight: .medium))
                }
                if let title {
                    Text(title)
                        .font(size.font)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, size.padding)
            .frame(height: size.height)
            .background(
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .strokeBorder(stroke, lineWidth: 0.75)
            )
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .strokeBorder(Theme.ring, lineWidth: 2)
                        .padding(-3)
                }
            }
            .opacity(isDisabled ? 0.5 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle())
        .disabled(isDisabled)
        .focused($focused)
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: hovering)
        .animation(Motion.fade, value: isDisabled)
        .accessibilityLabel(title ?? systemImage ?? "")
    }

    private var foreground: Color {
        switch variant {
        case .primary: Theme.primaryForeground
        case .secondary, .outline: Theme.ink
        case .ghost: Theme.bodyText
        case .link: Theme.accent
        }
    }

    private var fill: Color {
        switch variant {
        case .primary: Theme.primary
        case .secondary: Theme.pill
        case .outline: hovering ? Theme.hover : Theme.card
        case .ghost: hovering ? Theme.hover : .clear
        case .link: .clear
        }
    }

    private var stroke: Color {
        variant == .outline ? Theme.border : .clear
    }
}

// MARK: - Card (ported from shadcn `card`)

extension View {
    /// The shadcn card surface: card fill, 1px hairline, continuous radius.
    func cardSurface(
        radius: CGFloat = Radius.md,
        fill: Color = Theme.card,
        border: Color = Theme.hairline,
        lineWidth: CGFloat = 0.75
    ) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(border, lineWidth: lineWidth)
        )
    }
}

/// shadcn's card anatomy: `CardHeader` (title / description / action) over
/// `CardContent`, closed by `CardFooter`. 16pt padding at the app's density.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    var spacing: CGFloat = 14
    var radius: CGFloat = Radius.md
    var isHovering: Bool = false
    var fill: Color = Theme.card
    var border: Color = Theme.hairline
    var lineWidth: CGFloat = 0.75
    var glass: Bool = false
    var castsShadow: Bool = false

    @ViewBuilder var content: () -> Content

    var body: some View {
        let panel = VStack(alignment: .leading, spacing: spacing) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)

        Group {
            if glass {
                panel.glassSurface(radius: radius, castsShadow: castsShadow)
            } else {
                panel.cardSurface(
                    radius: radius,
                    fill: isHovering ? Theme.hover : fill,
                    border: isHovering ? Theme.accent.opacity(0.35) : border,
                    lineWidth: isHovering ? 1 : lineWidth
                )
            }
        }
    }
}

// MARK: - Cursor spotlight (Magic Bento port)

/// Pointer-following spotlight and rim glow. Deliberately applied only to the
/// bento-style cards (Home recents, device cards), never to text-heavy panels.
struct CursorGlowModifier: ViewModifier {
    var radius: CGFloat = 260
    @State private var point: CGPoint?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content
            .overlay {
                if !reduceTransparency {
                    GeometryReader { proxy in
                        let center = point.map {
                            UnitPoint(
                                x: $0.x / max(proxy.size.width, 1),
                                y: $0.y / max(proxy.size.height, 1)
                            )
                        } ?? .center
                        ZStack {
                            RadialGradient(
                                colors: [Theme.accent.opacity(point == nil ? 0 : 0.10), .clear],
                                center: center,
                                startRadius: 0,
                                endRadius: radius
                            )
                            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                .strokeBorder(
                                    RadialGradient(
                                        colors: [Theme.accent.opacity(point == nil ? 0 : 0.38), .clear],
                                        center: center,
                                        startRadius: 0,
                                        endRadius: radius
                                    ),
                                    lineWidth: 0.75
                                )
                        }
                        .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    }
                    .allowsHitTesting(false)
                }
            }
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): point = location
                case .ended: point = nil
                }
            }
            .animation(Motion.fade, value: point == nil)
    }
}

extension View {
    func cursorGlow(radius: CGFloat = 260) -> some View {
        modifier(CursorGlowModifier(radius: radius))
    }
}

// MARK: - Border glow (Composer)

/// A permanent 1.2pt amethyst border with a purple glow that starts just
/// outside the edge and decays inward on an inverse-log curve. The glow shows
/// only on hover and only while `active` (a new, still-empty session).
/// Reduce Transparency removes the glow but keeps the border.
struct BorderGlowModifier: ViewModifier {
    var radius: CGFloat = Radius.lg
    var active: Bool = true
    @State private var hovering = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Theme.accent.opacity(0.55), lineWidth: 1.2)
                    .allowsHitTesting(false)
            }
            .overlay {
                if active {
                    HoverTrackingView { hovering = $0 }
                }
            }
            .overlay {
                if active && hovering && !reduceTransparency {
                    glow
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(Motion.fade, value: hovering)
            .animation(Motion.fade, value: active)
    }

    private var glow: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius + 4, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.10), lineWidth: 8)
                .blur(radius: 7)
                .padding(-4)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.45), lineWidth: 1.2)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.20), lineWidth: 3)
                .blur(radius: 2)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.12), lineWidth: 7)
                .blur(radius: 3)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.07), lineWidth: 14)
                .blur(radius: 4)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.035), lineWidth: 26)
                .blur(radius: 5)
        }
    }
}

/// Transparent hover tracker that still reports while the pointer is over
/// embedded AppKit views (the composer's `NSTextView`). Never consumes clicks.
private struct HoverTrackingView: NSViewRepresentable {
    var onChange: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: TrackingView, context: Context) {
        nsView.onChange = onChange
    }

    final class TrackingView: NSView {
        var onChange: ((Bool) -> Void)?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            for area in trackingAreas { removeTrackingArea(area) }
            addTrackingArea(
                NSTrackingArea(
                    rect: bounds,
                    options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                    owner: self,
                    userInfo: nil
                )
            )
        }

        override func mouseEntered(with event: NSEvent) { onChange?(true) }
        override func mouseExited(with event: NSEvent) { onChange?(false) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

extension View {
    func borderGlow(radius: CGFloat = Radius.lg, active: Bool = true) -> some View {
        modifier(BorderGlowModifier(radius: radius, active: active))
    }
}

struct CardTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Typeface.h3)
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}

struct CardDescription: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Typeface.micro)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct CardHeader: View {
    let title: String
    var description: String?
    var trailing: String?
    var icon: String?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(Theme.accentSoft)
                    )
            }
            VStack(alignment: .leading, spacing: 3) {
                CardTitle(text: title)
                if let description {
                    CardDescription(text: description)
                }
            }
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing)
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
        }
    }
}

struct CardContent<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CardFooter<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 8) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Badge (ported from shadcn `badge`)

enum BadgeVariant {
    case primary, secondary, outline, muted
}

/// shadcn badges on the monochrome + amethyst palette; the word is always
/// shown, so state never rides on colour alone.
struct Badge: View {
    let text: String
    var variant: BadgeVariant = .secondary

    var body: some View {
        Text(text)
            .font(Typeface.micro)
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Capsule().fill(fill))
            .overlay(Capsule().strokeBorder(stroke, lineWidth: 0.5))
    }

    private var foreground: Color {
        switch variant {
        case .primary: Theme.accent
        case .secondary, .outline: Theme.bodyText
        case .muted: Theme.muted
        }
    }

    private var fill: Color {
        switch variant {
        case .primary: Theme.accent.opacity(0.10)
        case .secondary: Theme.pill
        case .outline: .clear
        case .muted: Theme.muted.opacity(0.10)
        }
    }

    private var stroke: Color {
        switch variant {
        case .primary: Theme.accent.opacity(0.28)
        case .secondary, .outline: Theme.hairline
        case .muted: Theme.muted.opacity(0.28)
        }
    }
}

// MARK: - Separator (ported from shadcn `separator`)

struct Separator: View {
    var axis: Axis = .horizontal
    var color: Color = Theme.hairline

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(
                width: axis == .vertical ? 0.5 : nil,
                height: axis == .horizontal ? 0.5 : nil
            )
    }
}

// MARK: - Callout (ported from shadcn `alert`)

/// shadcn's Alert: icon, title, optional monospace label and description.
/// `warning` uses ink weight, never a second hue.
struct Callout: View {
    enum Variant { case info, warning }

    var icon: String = "info.circle"
    let title: String
    var code: String?
    var detail: String?
    var variant: Variant = .info
    var fill: Color = Theme.card

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(variant == .warning ? Theme.ink : Theme.muted)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(Theme.muted.opacity(0.10))
                )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(Typeface.uiMedium)
                        .foregroundStyle(Theme.ink)
                    if let code {
                        Text(code)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.muted)
                    }
                }
                if let detail {
                    Text(detail)
                        .font(Typeface.ui)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 620, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(
            fill: fill,
            border: variant == .warning ? Theme.ink.opacity(0.5) : Theme.hairline
        )
    }
}

// MARK: - Tabs (ported from shadcn `tabs`)

/// The segmented `TabsList` idiom: capsule track, card-coloured active pill.
struct Tabs<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, label: String)]

    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { index in
                trigger(options[index])
            }
        }
        .padding(2)
        .glassCapsule()
    }

    private func trigger(_ option: (value: Value, label: String)) -> some View {
        let selected = selection == option.value
        return Button {
            withAnimation(Motion.enabled(Motion.fade, reduce: reduceMotion)) {
                selection = option.value
            }
        } label: {
            Text(option.label)
                .font(Typeface.micro)
                .foregroundStyle(selected ? Theme.ink : Theme.muted)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background {
                    if selected {
                        ZStack {
                            Capsule().fill(Theme.glassActive)
                            Capsule().strokeBorder(Theme.glassBorder, lineWidth: 0.5)
                        }
                        .matchedGeometryEffect(id: "tab", in: namespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusRing().actionTarget()
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Sidebar (ported from shadcn `sidebar`)

/// A docked sidebar: fixed width, header / scrolling content / footer, and one
/// hairline on the workspace edge.
struct Sidebar<Header: View, Content: View, Footer: View>: View {
    enum Edge { case leading, trailing }

    var edge: Edge = .leading
    var width: CGFloat = 256

    @ViewBuilder var header: () -> Header
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(spacing: 0) {
            header()
            Separator()
            content()
            footer()
        }
        .frame(width: width)
        .glassPanel()
        .overlay(alignment: edge == .leading ? .trailing : .leading) {
            Separator(axis: .vertical)
        }
        .shadow(
            color: Theme.glassShadow.opacity(0.9),
            radius: 24,
            x: edge == .leading ? 10 : -10
        )
    }
}

/// A labelled section inside a sidebar (`SidebarGroup` + `SidebarGroupLabel`).
struct SidebarGroup<Content: View>: View {
    var label: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let label {
                MicroLabel(text: label)
                    .padding(.horizontal, 12)
                    .padding(.top, 14)
                    .padding(.bottom, 4)
            }
            content()
        }
    }
}

/// A sidebar row's hover/active surface. Content stays free to hold its own
/// buttons, so a row can carry a trailing menu without nesting buttons.
struct SidebarItem<Content: View>: View {
    var isActive: Bool = false
    var highlightsOnHover: Bool = true
    @ViewBuilder var content: () -> Content

    @State private var hovering = false

    var body: some View {
        content()
            .background(
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .fill(isActive ? Theme.hover : (hovering && highlightsOnHover ? Theme.hover.opacity(0.6) : .clear))
            )
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(Motion.fade, value: hovering)
            .animation(Motion.fade, value: isActive)
    }
}

// MARK: - Chart (ported from shadcn `chart`)

struct ChartDatum: Identifiable {
    var id: String { label }
    let label: String
    let value: Double
}

/// Chart container: title row, optional description/trailing reading, and the
/// plotted content at a fixed height.
struct ChartContainer<Content: View>: View {
    let title: String
    var description: String?
    var trailing: String?
    var height: CGFloat = 120

    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Typeface.uiMedium)
                        .foregroundStyle(Theme.ink)
                    if let description {
                        CardDescription(text: description)
                    }
                }
                Spacer(minLength: 4)
                if let trailing {
                    Text(trailing)
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.bodyText)
                        .lineLimit(1)
                }
            }
            content()
                .frame(height: height)
                .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .contain)
    }
}

/// Horizontal bar plot for a 0…max series (the OCEAN profile).
struct BarChart: View {
    let data: [ChartDatum]
    var maxValue: Double = 100
    var labelWidth: CGFloat = 122

    var body: some View {
        VStack(spacing: 7) {
            ForEach(data) { datum in
                HStack(spacing: 10) {
                    Text(datum.label)
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .frame(width: labelWidth, alignment: .leading)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.pill)
                            Capsule()
                                .fill(Theme.accent)
                                .frame(width: proxy.size.width * Self.fraction(datum.value, of: maxValue))
                        }
                    }
                    .frame(height: 6)
                    Text("\(Int(datum.value))")
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.bodyText)
                        .frame(width: 26, alignment: .trailing)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    static func fraction(_ value: Double, of maxValue: Double) -> CGFloat {
        guard maxValue > 0 else { return 0 }
        return CGFloat(min(max(value / maxValue, 0), 1))
    }
}

// MARK: - Empty state (ported from shadcn `empty`)

struct EmptyState: View {
    var icon: String = "tray"
    let title: String
    var detail: String?

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.muted)
            Text(title)
                .font(Typeface.uiMedium)
                .foregroundStyle(Theme.bodyText)
            if let detail {
                Text(detail)
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }
}

// MARK: - Page header

struct PageHeader: View {
    let title: String
    let subtitle: String
    var badge: String?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typeface.title)
                    .tracking(-0.4)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 4)
            if let badge {
                Text(badge)
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - Detail header

/// A focused detail pane's item header: uppercase eyebrow, serif title and
/// optional trailing meta. The same anatomy as Tools & MCP.
struct DetailHeader: View {
    let eyebrow: String
    let title: String
    var trailing: String?
    var titleFont: Font = Typeface.assistantHeading

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            MicroLabel(text: eyebrow)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title)
                    .font(titleFont)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if let trailing {
                    Text(trailing)
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }
}

// MARK: - Source list (sidebar rail)

/// One selectable row in a source rail: hover, selection fill, focus ring.
struct SourceRow<Content: View>: View {
    var selected: Bool
    var accessibilityValue: String? = nil
    var action: () -> Void
    @ViewBuilder var content: () -> Content
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            content()
                .padding(.horizontal, 10)
                .frame(minHeight: 28)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(
                            selected
                                ? Theme.accent.opacity(0.08)
                                : (hovering ? Theme.hover.opacity(0.5) : .clear)
                        )
                )
                .overlay(alignment: .leading) {
                    if selected {
                        Capsule()
                            .fill(Theme.accent)
                            .frame(width: 2)
                            .padding(.vertical, 6)
                            .padding(.leading, 3)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .animation(Motion.fade, value: hovering)
        }
        .buttonStyle(.plain)
        .focusRing().actionTarget()
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(accessibilityValue ?? "")
    }
}

/// Group heading inside a source rail.
struct SourceGroupLabel: View {
    let text: String

    var body: some View {
        MicroLabel(text: text)
            .padding(.horizontal, 10)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A rail group heading with trailing content: a count or a group action
/// (Browse / Add). The label owns the top inset, so trailing content matches it.
struct SourceGroupHeader<Trailing: View>: View {
    let text: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 6) {
            SourceGroupLabel(text: text)
            Spacer(minLength: 4)
            trailing()
                .padding(.trailing, 10)
                .padding(.top, 12)
        }
    }
}

// MARK: - Workspace chip

/// The attached-workspace chip: choose a folder or remove the attachment.
struct WorkspaceMenu: View {
    @Environment(AppState.self) private var app
    var height: CGFloat = 32

    var body: some View {
        Menu {
            Button("Choose Folder…") { app.pickWorkspace() }
            if !app.workspaceLabel.isEmpty {
                Button("Remove Workspace", role: .destructive) { app.removeWorkspace() }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "folder")
                    .font(.system(size: 13))
                Text(app.workspaceLabel.isEmpty ? "No workspace" : app.workspaceLabel)
                    .font(Typeface.micro)
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, 8)
            .frame(height: height)
            .background(Capsule().fill(Theme.pill))
            .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Workspace")
        .help(
            app.workspaceLabel.isEmpty
                ? "Choose a workspace folder"
                : "Workspace: \(app.workspaceLabel)"
        )
    }
}
