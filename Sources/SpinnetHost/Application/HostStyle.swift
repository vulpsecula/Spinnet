import AppKit
import SpinnetCore
import QuartzCore

enum HostStyle {
    enum Radius {
        static let key: CGFloat = 10
        static let keyInner: CGFloat = 6
        static let selectedKey: CGFloat = 16
        static let chip = Settings.Radius.md
        static let panel = Settings.Radius.x2l
        static let sheet = Settings.Radius.x2l
        static let card = Settings.Radius.md
        static let field = Settings.Radius.sm
    }

    enum Space {
        static let s: CGFloat = 8
        static let l: CGFloat = 16
    }

    static let gutter: CGFloat = 3
    static let buttonHeight = Settings.Control.sm
    static let titleBarHeight = Settings.Control.lg
    static let titleBarButton = Settings.Control.sm
    static let titleBarInset = Settings.Space.s2
    static let panelContentInset = Settings.Space.s4
    static let panelSurfaceInset = Settings.Space.s2
    static let panelSurfaceRadius = Settings.Radius.lg
    static let panelSubtitleHeight: CGFloat = 22
    static let hostWindowLightVeil: CGFloat = 0.74
    static let confirmationWidth: CGFloat = 372
    static let confirmationDetailsWidth: CGFloat = 480
    static let contrastLine = dynamic(light: 0x1D1D1F, dark: 0xF5F5F7, lightAlpha: 0.30, darkAlpha: 0.30)

    static let panelButtonFill = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.047, darkAlpha: 0.12)
    static let warningFill = dynamic(light: 0xD96A00, dark: 0xFF9500, lightAlpha: 0.13, darkAlpha: 0.16)
    static let taskOutputFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    static let warningGlyph = dynamic(light: 0xB85800, dark: 0xFFB454)

    enum Font {
        static let body = TextStyle.body.nsFont(scale: 1)
        static let sheetTitle = TextStyle.sheetTitle.nsFont(scale: 1)
    }

    enum TextStyle {
        static let windowTitle = Settings.Font.cta
        static let body = HostTextStyle(size: 13)
        static let bodyEmphasis = HostTextStyle(size: 13, weight: .semibold)
        static let secondary = HostTextStyle(size: 12)
        static let sectionLabel = HostTextStyle(size: 11, weight: .semibold)
        static let mono = HostTextStyle(size: 12, design: .monospaced)
        static let sheetTitle = Settings.Font.pageTitle
        static let wrappedLineSpacing: CGFloat = 2
    }

    static var accent: NSColor { .controlAccentColor }

    enum Status {
        static let done = NSColor.systemGreen
        static let needsAttention = NSColor.systemOrange
        static let failed = NSColor.systemRed
        static let warningText = dynamic(light: 0x9A4A00, dark: 0xFFB454)
        static let warningGlyph = dynamic(light: 0xD96A00, dark: 0xFF9500)
    }

    static func quietFill(_ opacity: Double = 0.07) -> NSColor { faded(.labelColor, opacity) }

    static func faded(_ color: NSColor, _ opacity: Double) -> NSColor {
        NSColor(name: nil) { appearance in
            var faded = NSColor.clear
            appearance.performAsCurrentDrawingAppearance {
                let concrete = color.cgColor
                faded = NSColor(cgColor: concrete)?.withAlphaComponent(concrete.alpha * opacity) ?? .clear
            }
            return faded
        }
    }

    static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || UserDefaults.standard.bool(forKey: reduceMotionDefaultsKey)
    }
    static let reduceMotionDefaultsKey = "appearance.reduce-motion" // Not localized: a saved key
    static let reduceMotionDidChange = Notification.Name("SpinnetReduceMotionDidChange") // Not localized: a notification name
    static func glassTextShadow(dark: Bool, reduceTransparency: Bool = HostStyle.reduceTransparency) -> NSShadow? {
        guard !reduceTransparency else { return nil }
        let shadow = NSShadow()
        shadow.shadowColor = dark ? NSColor(white: 0, alpha: 0.32) : NSColor(white: 1, alpha: 0.45)
        shadow.shadowBlurRadius = 2
        // Flipped and unflipped views alike: AppKit's shadow y points up.
        shadow.shadowOffset = NSSize(width: 0, height: -0.5)
        return shadow
    }

    static var reduceTransparency: Bool {
        displayOptions?.reduceTransparency ?? NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }
    static var increaseContrast: Bool {
        displayOptions?.increaseContrast ?? NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }
    static var displayOptions: (reduceTransparency: Bool, increaseContrast: Bool)?

    static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return rgb(isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        }
    }

    static func dynamicNSColor(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> NSColor {
        dynamic(light: light, dark: dark, lightAlpha: lightAlpha, darkAlpha: darkAlpha)
    }

    static func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    enum Settings {
        enum Radius {
            static let iconWell: CGFloat = 8
            static let xs: CGFloat = 8
            static let sm: CGFloat = 10
            static let md: CGFloat = 12
            static let lg: CGFloat = 14
            static let xl: CGFloat = 16
            static let x2l: CGFloat = 22
            static let x3l: CGFloat = 24
        }

        enum Control {
            static let xs: CGFloat = 20
            static let sm: CGFloat = 28
            static let md: CGFloat = 36
            static let lg: CGFloat = 44
        }

        enum Space {
            static let s1: CGFloat = 4
            static let s2: CGFloat = 8
            static let s2_5: CGFloat = 10
            static let s3: CGFloat = 12
            static let s4: CGFloat = 16
            static let s5: CGFloat = 20
            static let s6: CGFloat = 24
            static let s8: CGFloat = 32
        }

        enum Font {
            static let footer = HostTextStyle(size: 11, weight: .medium)
            static let micro = HostTextStyle(size: 10, weight: .semibold)
            static let caption = HostTextStyle(size: 11, weight: .medium, monospacedDigit: true)
            static let bodySm = HostTextStyle(size: 12)
            static let bodySmMedium = HostTextStyle(size: 12, weight: .medium)
            static let bodySmStrong = HostTextStyle(size: 12, weight: .semibold)
            static let footerLink = HostTextStyle(size: 11, weight: .medium)
            static let bodyRegular = HostTextStyle(size: 13)
            static let body = HostTextStyle(size: 13, weight: .medium)
            static let bodyStrong = HostTextStyle(size: 13, weight: .semibold)
            static let cta = HostTextStyle(size: 14, weight: .semibold)
            static let pageTitle = HostTextStyle(size: 16, weight: .semibold)
            static let titleSm = HostTextStyle(size: 20, weight: .semibold)
        }

        enum Disclosure {
            static let duration: TimeInterval = 0.24
            static let controlPoints: [Float] = [0.22, 1, 0.36, 1]
            static let timing = CAMediaTimingFunction(controlPoints: controlPoints[0], controlPoints[1],
                                                     controlPoints[2], controlPoints[3])
        }

        static let badgeSize: CGFloat = 22
        static let badgeTint: Double = 0.14
        static let sectionHeadingGap = Space.s1
        static let footerHeight = Control.md
        static let sidebarFootHeight: CGFloat = 52
        static let sidebarBadgeRing = dynamic(light: 0xF8F8FA, dark: 0x292B30)
        /// Opaque: a template image tinted with a translucent colour keeps its own black.
        static let sidebarOffMark = dynamic(light: 0x76767B, dark: 0xAEAEB2)
        static let sidebarOffBadge = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.10)

        static let sidebarWidth: CGFloat = 220
        static let headerHeight: CGFloat = 52
        static let columnWidth: CGFloat = 560
        static let sideColumnWidth: CGFloat = 392
        static let stageInset: CGFloat = 10
        static let stageColumnContentTop: CGFloat = 56
        static let stageColumnTitleTop: CGFloat = 22
        static let glyphGap = Space.s1
        static let subtitleGap: CGFloat = 2
        static let popUpGap = Space.s1
        static let cardHeaderGap = Space.s2
        static let configurationStackGap = Space.s4
        static let appearanceSectionGap = Space.s5
        static let themeTileLabelGap = Space.s2
        static let marketplaceHeaderGap = Space.s3
        static let popUpPadding = Space.s2
        static let paneTitleGap = Space.s5
        static let paneTitleHeight: CGFloat = 20
        static func stageControlVeil(dark: Bool) -> CGFloat { dark ? 0.10 : 0.28 }
        static func stageControlEdge(dark: Bool) -> CGFloat { dark ? 0.18 : 0.55 }
        static let stageTextShadowOpacity: Float = 0.45
        static let stageTextShadowRadius: CGFloat = 2
        static let stageTextShadowDrop: CGFloat = 0.5
        static let historyDividerHeight: CGFloat = 16
        static let themeTilePictureHeight: CGFloat = 52
        static let themeTilePadding = Space.s1
        static let themeTilePictureRadius: CGFloat = 6
        static let themeTileSelectionWidth: CGFloat = 1.5
        static let themeTileSelectionOpacity: CGFloat = 0.72
        static let libraryUpdateButtonWidth: CGFloat = 90
        static let libraryUpdateBlockHeight: CGFloat = 52
        static let disabledStageControlOpacity: CGFloat = 0.35
        static let draggedPluginCardOpacity: CGFloat = 0.4
        static let marketplaceRowHeight: CGFloat = 60
        static let marketplaceRowGap: CGFloat = 2
        static let emptySearchTop: CGFloat = 84
        static let librarySearchWidth: CGFloat = 200
        static let marketplaceSearchWidth: CGFloat = 260
        static let marketplaceSortWidth: CGFloat = 96
        static let marketplaceDetailsBadge: CGFloat = 56
        static let configurationSheetSize = NSSize(width: 520, height: 478)
        static let pluginSheetWidth: CGFloat = 600
        static let columnSectionGap = Space.s4
        static let popUpMenuMinimumWidth: CGFloat = 184
        static var buttonGlass: (NSColor, NSColor?) {
            (Chrome.glass(0.96), dynamic(light: 0xF7F7F9, dark: 0x2A2C34, lightAlpha: 0.92, darkAlpha: 0.98))
        }
        static let pluginCard = NSSize(width: 192, height: 96)
        static let hairline: CGFloat = 0.5
        static let navigationButtonWidth = Control.md
        static let switchSize = NSSize(width: 52, height: 24)

        static let fill = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.05)
        static let cardFill = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.035, darkAlpha: 0.05)
        static var cardLine: NSColor {
            increaseContrast ? dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.30, darkAlpha: 0.30)
                : dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.08)
        }
    }

    /// The colours a user can give a single-colour Menu Item Icon.
    static func color(_ color: MenuItemIconColor) -> NSColor {
        switch color {
        case .gray: return iconGray
        case .red: return iconRed
        case .orange: return iconOrange
        case .ochre: return iconOchre
        case .green: return iconGreen
        case .teal: return iconTeal
        case .blue: return iconBlue
        case .purple: return iconPurple
        case .pink: return iconPink
        }
    }

    private static let iconGray = dynamic(light: 0x808080, dark: 0xA0A0A4)
    private static let iconRed = dynamic(light: 0xB85C4C, dark: 0xE08172)
    private static let iconOrange = dynamic(light: 0xB9743D, dark: 0xDC9760)
    private static let iconOchre = dynamic(light: 0x9F8034, dark: 0xC9A852)
    private static let iconGreen = dynamic(light: 0x5F9843, dark: 0x86BF69)
    private static let iconTeal = dynamic(light: 0x578F7C, dark: 0x7FB9A5)
    private static let iconBlue = dynamic(light: 0x5B7AD8, dark: 0x8DA6F5)
    private static let iconPurple = dynamic(light: 0x7D65DE, dark: 0xA896F6)
    private static let iconPink = dynamic(light: 0xB05C80, dark: 0xD98BAB)

    enum Chrome {
        static let window = NSColor.windowBackgroundColor
        static func line(_ opacity: Double) -> NSColor {
            dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: opacity, darkAlpha: opacity * 0.8)
        }
        static func well(_ opacity: Double) -> NSColor {
            dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: opacity * 0.75, darkAlpha: opacity * 1.1)
        }
        static let label = NSColor.labelColor
        static let strongLabel = NSColor.labelColor
        static let body = NSColor.labelColor
        static let secondary = NSColor.secondaryLabelColor
        static let tertiary = NSColor.tertiaryLabelColor
        static let refused = dynamic(light: 0xC01F2F, dark: 0xFF6B76)
        static let refusedText = dynamic(light: 0x9B1C28, dark: 0xFF8A93)
        static func removalFill(highlighted: Bool, pressed: Bool) -> NSColor? {
            guard highlighted else { return nil }
            return refused.withAlphaComponent(pressed ? 0.24 : 0.18)
        }
        static func glass(_ opacity: Double) -> NSColor {
            dynamic(light: 0xFFFFFF, dark: 0x2A2C34, lightAlpha: opacity, darkAlpha: min(1, opacity + 0.06))
        }
        static let highlight = dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.85, darkAlpha: 0.08)
        static let shadow = dynamic(light: 0x142850, dark: 0x000000, lightAlpha: 1, darkAlpha: 1)
    }

    static var accentGradient: (top: NSColor, bottom: NSColor) {
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        let top = accent.blended(withFraction: 0.16, of: .white) ?? accent
        return (top, accent)
    }

    static let opaqueLight = NSColor(srgbRed: 0xF3 / 255.0, green: 0xF5 / 255.0, blue: 0xFA / 255.0, alpha: 1)
    static let opaqueDark = NSColor(srgbRed: 0x2A / 255.0, green: 0x2E / 255.0, blue: 0x3A / 255.0, alpha: 1)
}

enum HostMotion {
    case raise
    case settle
    case openClose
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

    var caSpring: (stiffness: CGFloat, damping: CGFloat) {
        let omega = 2 * Double.pi / response
        return (CGFloat(omega * omega), CGFloat(2 * dampingFraction * omega))
    }
}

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

    private static let tolerance: CGFloat = 0.0005

    var isSettled: Bool { abs(target - value) < Self.tolerance && abs(velocity) < 0.001 }

    mutating func reset(to value: CGFloat) {
        self.value = value
        target = value
        velocity = 0
    }

    mutating func shift(by distance: CGFloat) { value += distance }

    mutating func step(_ dt: CGFloat) {
        (value, velocity) = state(after: dt)
        if isSettled { value = target; velocity = 0 }
    }

    func state(after seconds: CGFloat, reducesMotion: Bool = HostStyle.reduceMotion) -> (value: CGFloat, velocity: CGFloat) {
        guard !isSettled, seconds.isFinite else { return (target, 0) }
        guard seconds > 0 else { return (value, velocity) }
        if reducesMotion {
            let reach = seconds / 0.12
            return (value + max(-reach, min(reach, target - value)), 0)
        }
        let (decayRate, frequency, start, push) = terms
        let decay = exp(-decayRate * seconds)
        guard frequency > 0 else {
            let distance = start + push * seconds
            return (target + decay * distance, decay * (push - decayRate * distance))
        }
        let c = cos(frequency * seconds), s = sin(frequency * seconds)
        return (target + decay * (start * c + push * s),
                decay * ((push * frequency - decayRate * start) * c - (start * frequency + decayRate * push) * s))
    }

    var timeToSettle: TimeInterval {
        guard !isSettled else { return 0 }
        if HostStyle.reduceMotion { return Double(abs(target - value)) * 0.12 }
        let (decayRate, frequency, start, push) = terms
        var seconds: CGFloat = 0
        while seconds < 2 {
            seconds += 1 / 120
            let swing = frequency > 0 ? hypot(start, push) : abs(start) + abs(push) * seconds
            if swing * exp(-decayRate * seconds) < Self.tolerance { break }
        }
        return Double(seconds)
    }

    private var terms: (decayRate: CGFloat, frequency: CGFloat, start: CGFloat, push: CGFloat) {
        let omega = 2 * CGFloat.pi / CGFloat(motion.response), damping = CGFloat(motion.dampingFraction)
        let start = value - target, decayRate = damping * omega
        guard damping < 1 else { return (omega, 0, start, velocity + omega * start) }
        let frequency = omega * (1 - damping * damping).squareRoot()
        return (decayRate, frequency, start, (velocity + decayRate * start) / frequency)
    }
}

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

    func opaque(dark: Bool) -> NSColor {
        switch self {
        case .panel, .sheet:
            return dark ? HostStyle.rgb(0x1E1E20) : .white
        default:
            return dark ? HostStyle.opaqueDark : HostStyle.opaqueLight
        }
    }

    var isHostPanel: Bool { self == .panel || self == .sheet }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

final class HostGlassView: NSView {
    private var glass: HostGlass
    private var cornerRadius: CGFloat
    private var veil: CGFloat?
    private var effect: NSView?
    private let tint = CAGradientLayer()
    private let border = CAShapeLayer()
    private var observers: [NSObjectProtocol] = []
    private let increaseContrast: () -> Bool

    init(glass: HostGlass, cornerRadius: CGFloat, veil: CGFloat? = nil,
         increaseContrast: @escaping () -> Bool = { HostStyle.increaseContrast }) {
        self.increaseContrast = increaseContrast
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
        let inset = border.lineWidth / 2
        let rect = bounds.insetBy(dx: inset, dy: inset)
        if rect.width > 0, rect.height > 0 {
            let radius = min(max(0, cornerRadius - inset), rect.width / 2, rect.height / 2)
            border.path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        } else {
            border.path = nil
        }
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
            if veil == nil, #available(macOS 26.0, *) {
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
                let colour = dark ? fill.top : NSColor(white: 1, alpha: veil)
                fill = (colour, colour)
            }
            tint.colors = [fill.top.cgColor, fill.bottom.cgColor]
            tint.startPoint = CGPoint(x: 0.5, y: 1)
            tint.endPoint = CGPoint(x: 0.5, y: 0)
            if tint.superlayer == nil { layer?.addSublayer(tint) }
        }

        if increaseContrast() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                border.fillColor = nil
                border.strokeColor = (glass.isHostPanel ? HostStyle.contrastLine : NSColor.labelColor.withAlphaComponent(0.4)).cgColor
                border.lineWidth = glass.isHostPanel ? HostStyle.Settings.hairline : 1
            }
            if border.superlayer == nil { layer?.addSublayer(border) }
        } else {
            border.removeFromSuperlayer()
        }
        needsLayout = true
    }
}
