import AppKit
import SwiftUI

/// SwiftUI representations of the Host's AppKit tokens.
enum SwiftUIHostStyle {
    /// Each text style's SwiftUI system font, built as before with
    /// `Font.system(size:weight:design:)` rather than wrapping the NSFont.
    enum Font {
        static let windowTitle = HostStyle.TextStyle.windowTitle.font(scale: 1)
        static let body = HostStyle.TextStyle.body.font(scale: 1)
        static let bodyEmphasis = HostStyle.TextStyle.bodyEmphasis.font(scale: 1)
        static let secondary = HostStyle.TextStyle.secondary.font(scale: 1)
        static let sectionLabel = HostStyle.TextStyle.sectionLabel.font(scale: 1)
        static let mono = HostStyle.TextStyle.mono.font(scale: 1)
        static let sheetTitle = HostStyle.TextStyle.sheetTitle.font(scale: 1)
    }

    enum Status {
        static let done = Color(nsColor: HostStyle.Status.done)
        static let needsAttention = Color(nsColor: HostStyle.Status.needsAttention)
        static let failed = Color(nsColor: HostStyle.Status.failed)
        static let ongoing = Color(nsColor: HostStyle.Status.ongoing)
    }

    enum Chrome {
        static let window = Color(nsColor: HostStyle.Chrome.window)
        static let sidebarTop = Color(nsColor: HostStyle.Chrome.sidebarTop)
        static let sidebarBottom = Color(nsColor: HostStyle.Chrome.sidebarBottom)
        static let label = Color(nsColor: HostStyle.Chrome.label)
        static let strongLabel = Color(nsColor: HostStyle.Chrome.strongLabel)
        static let body = Color(nsColor: HostStyle.Chrome.body)
        static let secondary = Color(nsColor: HostStyle.Chrome.secondary)
        static let tertiary = Color(nsColor: HostStyle.Chrome.tertiary)
        static let refused = Color(nsColor: HostStyle.Chrome.refused)
        static let refusedText = Color(nsColor: HostStyle.Chrome.refusedText)
        static let highlight = Color(nsColor: HostStyle.Chrome.highlight)
        static let shadow = Color(nsColor: HostStyle.Chrome.shadow)
        static func line(_ opacity: Double) -> Color { Color(nsColor: HostStyle.Chrome.line(opacity)) }
        static func well(_ opacity: Double) -> Color { Color(nsColor: HostStyle.Chrome.well(opacity)) }
        static func glass(_ opacity: Double) -> Color { Color(nsColor: HostStyle.Chrome.glass(opacity)) }
    }

    static func quietFill(_ opacity: Double = 0.07) -> Color { Color(nsColor: HostStyle.quietFill(opacity)) }

    static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: HostStyle.dynamic(light: light, dark: dark, lightAlpha: lightAlpha, darkAlpha: darkAlpha))
    }

    static var accentGradient: LinearGradient {
        let (top, bottom) = HostStyle.accentGradient
        return LinearGradient(colors: [Color(nsColor: top), Color(nsColor: bottom)], startPoint: .top, endPoint: .bottom)
    }

    static var accentShadow: Color { Color(nsColor: HostStyle.accentShadow) }
}

// MARK: - Motion

extension HostMotion {
    /// The SwiftUI animation, or the 120 ms cross-fade under Reduce Motion.
    var animation: Animation {
        HostStyle.reduceMotion ? .easeInOut(duration: 0.12)
            : .spring(response: response, dampingFraction: dampingFraction)
    }
}

// MARK: - Glass

/// Glass behind a SwiftUI surface: native Liquid Glass on macOS 26 and
/// later, a blur with the material's tint before that, an opaque fill under
/// Reduce Transparency, and a 1 px border under Increase Contrast.
struct HostGlassBackground: NSViewRepresentable {
    let glass: HostGlass
    var cornerRadius: CGFloat?
    /// A flat white veil of this opacity over a blur of the window's own
    /// content instead of the material: the Settings stage's panels, drawn
    /// on their boards as `backdrop-filter: blur()` under white.
    var veil: CGFloat?

    func makeNSView(context: Context) -> HostGlassView {
        HostGlassView(glass: glass, cornerRadius: cornerRadius ?? glass.cornerRadius, veil: veil)
    }

    func updateNSView(_ view: HostGlassView, context: Context) {
        view.update(glass: glass, cornerRadius: cornerRadius ?? glass.cornerRadius, veil: veil)
    }
}

extension View {
    /// Places the view on a Host glass material, with that material's shape
    /// and outside shadows.
    func hostGlass(_ glass: HostGlass, cornerRadius: CGFloat? = nil) -> some View {
        modifier(HostGlassModifier(glass: glass, cornerRadius: cornerRadius ?? glass.cornerRadius))
    }
}

private struct HostGlassModifier: ViewModifier {
    let glass: HostGlass
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shadows = glass.shadows(dark: colorScheme == .dark)
        content
            .background(HostGlassBackground(glass: glass, cornerRadius: cornerRadius))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.black.opacity(0.001))
                    .shadow(color: Color(nsColor: shadows.first?.color ?? .clear),
                            radius: (shadows.first?.blur ?? 0) / 2, y: shadows.first?.y ?? 0)
                    .shadow(color: Color(nsColor: shadows.dropFirst().first?.color ?? .clear),
                            radius: (shadows.dropFirst().first?.blur ?? 0) / 2, y: shadows.dropFirst().first?.y ?? 0)
            }
    }
}

// MARK: - Title bar

/// The title bar every Host window that carries a Plugin shares, taken from
/// the Clipboard History window: Close at the left, the title centred with
/// an optional subtitle beneath, Pin at the right. 44 points high.
struct SwiftUIHostTitleBar: View {
    let title: String
    var subtitle: String?
    var closeLabel: String
    var closeHelp: String?
    let close: () -> Void
    var pin: Pin?

    struct Pin {
        let isPinned: Bool
        let label: String
        let help: String
        let toggle: () -> Void
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(title)
                    .hostFont(HostStyle.TextStyle.windowTitle)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, HostStyle.titleBarInset + HostStyle.titleBarButton + HostStyle.Space.s)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityLabel(title)
                HStack {
                    // Esc does what Close does, so the keyboard's Tab order
                    // starts at Pin; VoiceOver still reaches Close.
                    SwiftUIHostCircleButton(icon: .x, label: closeLabel, help: closeHelp ?? closeLabel, action: close)
                        .focusable(false)
                    Spacer(minLength: 0)
                    if let pin {
                        SwiftUIHostCircleButton(icon: pin.isPinned ? .pushPin : PhosphorIcon.pushPin.weight(.regular), label: pin.label, help: pin.help,
                                         isOn: pin.isPinned, action: pin.toggle)
                    }
                }
                .padding(.horizontal, HostStyle.titleBarInset)
            }
            .frame(height: HostStyle.titleBarHeight)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .hostFont(HostStyle.TextStyle.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, HostStyle.Space.l)
                    .frame(height: 22, alignment: .top)
            }
        }
    }
}

/// A 28-point circular button on a quiet fill, or on the accent when on.
struct SwiftUIHostCircleButton: View {
    let icon: PhosphorIcon
    let label: String
    var help: String?
    var isOn = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Phosphor(icon, size: 15)
                .foregroundStyle(isOn ? AnyShapeStyle(Color.white) : AnyShapeStyle(.secondary))
                .frame(width: HostStyle.titleBarButton, height: HostStyle.titleBarButton)
                .background(Circle().fill(isOn ? AnyShapeStyle(Color.accentColor)
                                          : AnyShapeStyle(SwiftUIHostStyle.quietFill(isHovered ? 0.12 : 0.07))))
                .contentShape(Circle())
        }
        // Borderless, so AppKit keeps it in the window's key view loop.
        .buttonStyle(.borderless)
        .onHover { isHovered = $0 }
        .animation(HostMotion.settle.animation, value: isOn)
        .help(help ?? label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Buttons

/// The Host's capsule button: 28 high (32 in sheets), quiet by default, the
/// accent for the safe default, red only for what cannot be undone.
struct HostCapsuleButtonStyle: ButtonStyle {
    enum Role { case quiet, accent, destructive }
    var role: Role = .quiet
    var height: CGFloat = HostStyle.buttonHeight
    var fillsWidth = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .hostFont(size: 13, weight: role == .quiet ? .medium : .semibold)
            .lineLimit(1)
            .foregroundStyle(role == .quiet ? AnyShapeStyle(Color.primary) : AnyShapeStyle(Color.white))
            .padding(.horizontal, 14)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .frame(height: height)
            .background(Capsule().fill(fill))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .scaleEffect(configuration.isPressed && !HostStyle.reduceMotion ? 0.97 : 1)
            .animation(HostMotion.settle.animation, value: configuration.isPressed)
            .contentShape(Capsule())
    }

    private var fill: AnyShapeStyle {
        switch role {
        case .quiet: return AnyShapeStyle(SwiftUIHostStyle.quietFill(0.08))
        case .accent: return AnyShapeStyle(Color.accentColor)
        case .destructive: return AnyShapeStyle(Color.red)
        }
    }
}

// MARK: - Toast

/// The toast: an inverse chip with one line of plain text, near the pointer
/// without a Plugin View or at a view's foot inside one.
struct SwiftUIHostToastChip: View {
    let text: String
    var systemImage: String? = "checkmark.circle.fill"
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        HStack(spacing: HostStyle.Space.s) {
            if let systemImage {
                Image(systemName: systemImage)
                    .hostFont(size: 14, weight: .semibold)
                    .foregroundStyle(dark ? Color(red: 0.07, green: 0.45, blue: 0.23) : Color(red: 0.49, green: 0.89, blue: 0.63))
                    .accessibilityHidden(true)
            }
            Text(text)
                .hostFont(size: 13, weight: .medium)
                .lineLimit(1)
                .foregroundStyle(dark ? Color(red: 0.06, green: 0.07, blue: 0.12) : .white)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: HostStyle.Radius.chip, style: .continuous)
            .fill(dark ? Color(red: 0.96, green: 0.97, blue: 0.99).opacity(0.9) : Color(red: 0.12, green: 0.13, blue: 0.2).opacity(0.84)))
        .shadow(color: .black.opacity(dark ? 0.4 : 0.2), radius: 10, y: 8)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Cards

extension View {
    /// A grouped card on a Settings page: a quiet fill and the card radius.
    func hostCard(padding: CGFloat = HostStyle.Space.l) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: HostStyle.Radius.card, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.7)))
            .overlay {
                RoundedRectangle(cornerRadius: HostStyle.Radius.card, style: .continuous)
                    .strokeBorder(HostStyle.increaseContrast ? Color.primary.opacity(0.4) : Color.primary.opacity(0.06))
            }
    }

    /// The small caps label above a group.
    func hostSectionLabel() -> some View {
        self.hostFont(HostStyle.TextStyle.sectionLabel)
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
    }
}
