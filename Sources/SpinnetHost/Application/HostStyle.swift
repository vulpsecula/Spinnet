import AppKit
import SwiftUI

/// The Host System's foundations (#115, Host canvas "Foundations"): glass
/// materials, type, shape, space and motion shared by every Host-owned
/// surface. Values are points at the Medium Menu Size; Menu geometry scales
/// with Menu Size, panels and sheets do not.
enum HostStyle {
    // MARK: Shape and space

    enum Radius {
        static let key: CGFloat = 10
        static let keyInner: CGFloat = 6
        static let selectedKey: CGFloat = 16
        static let chip: CGFloat = 12
        static let panel: CGFloat = 22
        static let sheet: CGFloat = 26
        static let card: CGFloat = 14
        static let field: CGFloat = 9
    }

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }

    /// The gutter between two Menu keys.
    static let gutter: CGFloat = 3
    static let buttonHeight: CGFloat = 28
    static let titleBarHeight: CGFloat = 44
    static let titleBarButton: CGFloat = 28
    static let titleBarInset: CGFloat = 14

    // MARK: Type

    enum Font {
        static let windowTitle = SwiftUI.Font.system(size: 14, weight: .semibold)
        static let body = SwiftUI.Font.system(size: 13)
        static let bodyEmphasis = SwiftUI.Font.system(size: 13, weight: .semibold)
        static let secondary = SwiftUI.Font.system(size: 12)
        static let sectionLabel = SwiftUI.Font.system(size: 11, weight: .semibold)
        static let mono = SwiftUI.Font.system(size: 12, design: .monospaced)
        static let sheetTitle = SwiftUI.Font.system(size: 17, weight: .semibold)
    }

    /// The same type, for Settings, where Text Size scales it
    /// (`hostFont(_:)`).
    enum TextStyle {
        static let windowTitle = HostTextStyle(size: 14, weight: .semibold)
        static let body = HostTextStyle(size: 13)
        static let bodyEmphasis = HostTextStyle(size: 13, weight: .semibold)
        static let secondary = HostTextStyle(size: 12)
        static let sectionLabel = HostTextStyle(size: 11, weight: .semibold)
        static let mono = HostTextStyle(size: 12, design: .monospaced)
        static let sheetTitle = HostTextStyle(size: 17, weight: .semibold)
    }

    // MARK: Colour

    /// Spinnet has one accent: the macOS accent colour. It tints template
    /// icons on the Menu and the controls of Host windows.
    static var accent: NSColor { .controlAccentColor }

    /// Status colours, only on text and glyphs that report a state.
    enum Status {
        static let done = Color.green
        static let needsAttention = Color.orange
        static let failed = Color.red
        static let ongoing = Color.accentColor
    }

    /// A quiet neutral fill for controls and wells: 6–8% of the label colour.
    static func quietFill(_ opacity: Double = 0.07) -> Color { Color.primary.opacity(opacity) }

    // MARK: Accessibility settings

    /// The system's Reduce Motion, or Spinnet's own on the Appearance page.
    static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || UserDefaults.standard.bool(forKey: reduceMotionDefaultsKey)
    }
    /// Spinnet's own Reduce Motion, for whoever wants Spinnet still without
    /// changing macOS.
    static let reduceMotionDefaultsKey = "appearance.reduce-motion" // Not localized: a saved key
    /// Posted when Spinnet's own Reduce Motion is turned on or off.
    static let reduceMotionDidChange = Notification.Name("SpinnetReduceMotionDidChange") // Not localized: a notification name
    static var reduceTransparency: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    static var increaseContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }

    /// A colour with a Light and a Dark value, resolved by the drawing
    /// view's appearance.
    static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: dynamicNSColor(light: light, dark: dark, lightAlpha: lightAlpha, darkAlpha: darkAlpha))
    }

    static func dynamicNSColor(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return rgb(isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        }
    }

    static func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    /// The Settings window's colours (Host canvas, Settings page). The
    /// boards draw Light only; Dark keeps the same structure on the
    /// system's dark window greys.
    enum Chrome {
        static let window = dynamic(light: 0xF8FAFD, dark: 0x1E1F24)
        static let sidebarTop = dynamic(light: 0xEEF2F9, dark: 0x2B2D34)
        static let sidebarBottom = dynamic(light: 0xE8EDF6, dark: 0x26282E)
        /// Hairlines and rings: rgba(20,36,80,a) in Light, white in Dark.
        static func line(_ opacity: Double) -> Color {
            dynamic(light: 0x142450, dark: 0xFFFFFF, lightAlpha: opacity, darkAlpha: opacity * 0.8)
        }
        /// Wells and quiet buttons: rgba(22,36,80,a) in Light, white in Dark.
        static func well(_ opacity: Double) -> Color {
            dynamic(light: 0x162450, dark: 0xFFFFFF, lightAlpha: opacity, darkAlpha: opacity * 1.1)
        }
        static let label = dynamic(light: 0x1D1D1F, dark: 0xF2F3F7)
        static let strongLabel = dynamic(light: 0x10131F, dark: 0xF5F6FA)
        static let body = dynamic(light: 0x2B3040, dark: 0xD8DBE4)
        static let secondary = dynamic(light: 0x4A5060, dark: 0xA9AEBC)
        static let tertiary = dynamic(light: 0x6B7080, dark: 0x8C91A0)
        static let refused = dynamic(light: 0xC01F2F, dark: 0xFF6B76)
        static let refusedText = dynamic(light: 0x9B1C28, dark: 0xFF8A93)
        /// Glass panels on the stage: white at `opacity` in Light.
        static func glass(_ opacity: Double) -> Color {
            dynamic(light: 0xFFFFFF, dark: 0x2A2C34, lightAlpha: opacity, darkAlpha: min(1, opacity + 0.06))
        }
        /// The 1-point white line along a raised surface's top edge.
        static let highlight = dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.85, darkAlpha: 0.08)
        static let shadow = dynamic(light: 0x142850, dark: 0x000000, lightAlpha: 1, darkAlpha: 1)
    }

    /// The prominent fill of selected navigation rows and default buttons:
    /// the accent, lighter at the top (#2F86FF over #0A6CF0 for Blue).
    static var accentGradient: LinearGradient {
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        let top = accent.blended(withFraction: 0.16, of: .white) ?? accent
        return LinearGradient(colors: [Color(nsColor: top), Color(nsColor: accent)], startPoint: .top, endPoint: .bottom)
    }

    /// The shadow colour under accent fills: a darker accent.
    static var accentShadow: Color {
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        return Color(nsColor: accent.blended(withFraction: 0.25, of: .black) ?? accent)
    }

    /// Opaque stand-ins for glass under Reduce Transparency.
    static let opaqueLight = NSColor(srgbRed: 0xF3 / 255.0, green: 0xF5 / 255.0, blue: 0xFA / 255.0, alpha: 1)
    static let opaqueDark = NSColor(srgbRed: 0x2A / 255.0, green: 0x2E / 255.0, blue: 0x3A / 255.0, alpha: 1)
}

// MARK: - Motion

/// The Host's springs. Each starts from the value on screen, so a motion can
/// be interrupted and redirected; under Reduce Motion each becomes a short
/// cross-fade without overshoot or scale.
enum HostMotion {
    /// A key rising under the pointer: a little overshoot, because the
    /// pointer arrived with momentum.
    case raise
    /// A press or a running Action settling: no overshoot.
    case settle
    /// The Menu or a panel materialising, and the same path back.
    case openClose
    /// A layout change inside a window, such as a column widening.
    case layout

    var response: Double {
        switch self {
        case .raise: return 0.30
        case .settle: return 0.22
        case .openClose: return 0.34
        case .layout: return 0.36
        }
    }

    var dampingFraction: Double {
        switch self {
        case .raise: return 0.80
        case .settle, .openClose, .layout: return 1.0
        }
    }

    /// The SwiftUI animation, or the 120 ms cross-fade under Reduce Motion.
    var animation: Animation {
        HostStyle.reduceMotion ? .easeInOut(duration: 0.12)
            : .spring(response: response, dampingFraction: dampingFraction)
    }

    /// Stiffness and damping for a `CASpringAnimation` with unit mass,
    /// derived from response and damping fraction as SwiftUI does.
    var caSpring: (stiffness: CGFloat, damping: CGFloat) {
        let omega = 2 * Double.pi / response
        return (CGFloat(omega * omega), CGFloat(2 * dampingFraction * omega))
    }
}

/// A critically damped or under-damped spring stepped by hand, for views
/// that draw themselves (the Menu). It keeps its velocity across retargets,
/// so a motion reversed mid-flight continues without a jolt.
struct HostSpring {
    private(set) var value: CGFloat
    private(set) var velocity: CGFloat = 0
    var target: CGFloat
    var motion: HostMotion

    init(_ value: CGFloat, motion: HostMotion) {
        self.value = value
        self.target = value
        self.motion = motion
    }

    var isSettled: Bool { abs(target - value) < 0.0005 && abs(velocity) < 0.001 }

    /// Jumps to `value` with no motion.
    mutating func reset(to value: CGFloat) {
        self.value = value
        target = value
        velocity = 0
    }

    /// Advances by `dt` seconds. Under Reduce Motion the value moves
    /// linearly over 120 ms instead.
    mutating func step(_ dt: CGFloat) {
        guard !isSettled else { value = target; velocity = 0; return }
        if HostStyle.reduceMotion {
            let stepSize = dt / 0.12
            value += max(-stepSize, min(stepSize, target - value))
            velocity = 0
            return
        }
        let spring = motion.caSpring
        // Semi-implicit Euler in small substeps stays stable for these
        // stiffnesses at display rates.
        let steps = max(1, Int((dt / (1.0 / 240)).rounded(.up)))
        let h = dt / CGFloat(steps)
        for _ in 0..<steps {
            let acceleration = -spring.stiffness * (value - target) - spring.damping * velocity
            velocity += acceleration * h
            value += velocity * h
        }
        if isSettled { value = target; velocity = 0 }
    }
}

// MARK: - Glass

/// The five glass materials of the Host System.
enum HostGlass: CaseIterable {
    case key, selectedKey, panel, sheet, chip

    var cornerRadius: CGFloat {
        switch self {
        case .key: return HostStyle.Radius.key
        case .selectedKey: return HostStyle.Radius.selectedKey
        case .panel: return HostStyle.Radius.panel
        case .sheet: return HostStyle.Radius.sheet
        case .chip: return HostStyle.Radius.chip
        }
    }

    /// The tint laid over the blur, top and bottom (the same for a flat
    /// material), for Light or Dark.
    func fill(dark: Bool) -> (top: NSColor, bottom: NSColor) {
        func white(_ alpha: CGFloat) -> NSColor { NSColor(white: 1, alpha: alpha) }
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> NSColor {
            NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
        }
        switch (self, dark) {
        case (.key, false): return (white(0.42), white(0.24))
        case (.selectedKey, false): return (white(0.72), white(0.52))
        case (.panel, false): return (white(0.72), white(0.72))
        case (.sheet, false): return (white(0.82), white(0.82))
        case (.chip, false): return (white(0.64), white(0.64))
        case (.key, true): return (white(0.17), white(0.08))
        case (.selectedKey, true): return (white(0.32), white(0.20))
        case (.panel, true): return (rgb(40, 44, 60, 0.62), rgb(40, 44, 60, 0.62))
        case (.sheet, true): return (rgb(34, 38, 54, 0.76), rgb(34, 38, 54, 0.76))
        case (.chip, true): return (rgb(48, 52, 70, 0.62), rgb(48, 52, 70, 0.62))
        }
    }

    /// The material's shadows, outside the shape only: (y offset, blur, colour).
    func shadows(dark: Bool) -> [(y: CGFloat, blur: CGFloat, color: NSColor)] {
        let tint: (CGFloat) -> NSColor = { alpha in
            dark ? NSColor(srgbRed: 0, green: 0, blue: 10 / 255, alpha: alpha)
                : NSColor(srgbRed: 20 / 255, green: 36 / 255, blue: 80 / 255, alpha: alpha)
        }
        switch self {
        case .key: return []
        case .selectedKey:
            let key: (CGFloat) -> NSColor = { alpha in
                dark ? NSColor(srgbRed: 2 / 255, green: 5 / 255, blue: 15 / 255, alpha: alpha)
                    : NSColor(srgbRed: 18 / 255, green: 40 / 255, blue: 90 / 255, alpha: alpha)
            }
            return dark ? [(9, 22, key(0.55)), (2, 5, key(0.40))] : [(9, 22, key(0.32)), (2, 5, key(0.22))]
        case .panel: return dark ? [(24, 60, tint(0.5)), (2, 8, tint(0.3))] : [(24, 60, tint(0.28)), (2, 8, tint(0.12))]
        case .sheet: return dark ? [(30, 80, tint(0.58)), (4, 12, tint(0.34))] : [(30, 80, tint(0.34)), (4, 12, tint(0.14))]
        case .chip: return dark ? [(8, 20, tint(0.45))] : [(8, 20, tint(0.2))]
        }
    }

    /// The opaque colour used under Reduce Transparency.
    func opaque(dark: Bool) -> NSColor { dark ? HostStyle.opaqueDark : HostStyle.opaqueLight }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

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

/// The AppKit view behind `HostGlassBackground`, also usable directly as a
/// window's content background.
final class HostGlassView: NSView {
    private var glass: HostGlass
    private var cornerRadius: CGFloat
    private var veil: CGFloat?
    private var effect: NSView?
    private let tint = CAGradientLayer()
    private let border = CAShapeLayer()
    private var observers: [NSObjectProtocol] = []

    init(glass: HostGlass, cornerRadius: CGFloat, veil: CGFloat? = nil) {
        self.glass = glass
        self.cornerRadius = cornerRadius
        self.veil = veil
        super.init(frame: .zero)
        wantsLayer = true
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.rebuild() })
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    deinit { observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver) }

    func update(glass: HostGlass, cornerRadius: CGFloat, veil: CGFloat? = nil) {
        guard glass != self.glass || cornerRadius != self.cornerRadius || veil != self.veil else { return }
        self.glass = glass
        self.cornerRadius = cornerRadius
        self.veil = veil
        rebuild()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        rebuild()
    }

    override func layout() {
        super.layout()
        effect?.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tint.frame = bounds
        border.frame = bounds
        border.path = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: cornerRadius,
                             cornerHeight: cornerRadius, transform: nil)
        CATransaction.commit()
    }

    private func rebuild() {
        effect?.removeFromSuperview()
        effect = nil
        let dark = effectiveAppearance.isDark
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        if HostStyle.reduceTransparency {
            layer?.backgroundColor = glass.opaque(dark: dark).cgColor
            tint.removeFromSuperlayer()
        } else {
            layer?.backgroundColor = nil
            let view: NSView
            if veil != nil {
                let blur = NSVisualEffectView()
                // The lightest material: the veil over it sets the colour.
                blur.material = .popover
                blur.blendingMode = .withinWindow
                blur.state = .active
                view = blur
            } else if #available(macOS 26.0, *) {
                let native = NSGlassEffectView()
                native.cornerRadius = cornerRadius
                view = native
            } else {
                let blur = NSVisualEffectView()
                blur.material = glass == .chip ? .toolTip : .popover
                blur.blendingMode = .behindWindow
                blur.state = .active
                view = blur
            }
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view, positioned: .below, relativeTo: nil)
            effect = view
            var fill = glass.fill(dark: dark)
            if let veil {
                let colour = dark ? NSColor(srgbRed: 42 / 255, green: 44 / 255, blue: 52 / 255, alpha: min(1, veil + 0.06))
                    : NSColor(white: 1, alpha: veil)
                fill = (colour, colour)
            }
            tint.colors = [fill.top.cgColor, fill.bottom.cgColor]
            tint.startPoint = CGPoint(x: 0.5, y: 1)
            tint.endPoint = CGPoint(x: 0.5, y: 0)
            if tint.superlayer == nil { layer?.addSublayer(tint) }
        }

        if HostStyle.increaseContrast {
            border.fillColor = nil
            border.strokeColor = NSColor.labelColor.withAlphaComponent(0.4).cgColor
            border.lineWidth = 1
            if border.superlayer == nil { layer?.addSublayer(border) }
        } else {
            border.removeFromSuperlayer()
        }
        needsLayout = true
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
struct HostTitleBar: View {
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
                    HostCircleButton(icon: .x, label: closeLabel, help: closeHelp ?? closeLabel, action: close)
                        .focusable(false)
                    Spacer(minLength: 0)
                    if let pin {
                        HostCircleButton(icon: pin.isPinned ? .pushPin : PhosphorIcon.pushPin.weight(.regular), label: pin.label, help: pin.help,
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
struct HostCircleButton: View {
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
                                          : AnyShapeStyle(HostStyle.quietFill(isHovered ? 0.12 : 0.07))))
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
        case .quiet: return AnyShapeStyle(HostStyle.quietFill(0.08))
        case .accent: return AnyShapeStyle(Color.accentColor)
        case .destructive: return AnyShapeStyle(Color.red)
        }
    }
}

// MARK: - Toast

/// The toast: an inverse chip with one line of plain text, near the pointer
/// without a Plugin View or at a view's foot inside one.
struct HostToastChip: View {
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
