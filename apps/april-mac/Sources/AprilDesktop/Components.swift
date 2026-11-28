import SwiftUI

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

    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(
            radius: radius,
            fill: fill,
            border: isHovering ? Theme.accent.opacity(0.35) : border,
            lineWidth: isHovering ? 1 : lineWidth
        )
    }
}

struct CardTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Typeface.h3)
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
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
        .cardSurface(border: variant == .warning ? Theme.ink.opacity(0.5) : Theme.hairline)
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
        .background(Capsule().fill(Theme.pill))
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
                        Capsule()
                            .fill(Theme.card)
                            .matchedGeometryEffect(id: "tab", in: namespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusRing()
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
        .background(Theme.sidebar)
        .overlay(alignment: edge == .leading ? .trailing : .leading) {
            Separator(axis: .vertical)
        }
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
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(Typeface.title)
                    .tracking(-0.4)
                    .foregroundStyle(Theme.ink)
                Text(subtitle)
                    .font(Typeface.ui)
                    .foregroundStyle(Theme.muted)
            }
            if let badge {
                Badge(text: badge, variant: .primary)
            }
            Spacer()
        }
    }
}
