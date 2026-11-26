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
