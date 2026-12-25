import AppKit
import QuartzCore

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
        static let chip = Settings.Radius.md
        static let panel = Settings.Radius.x2l
        static let sheet = Settings.Radius.x2l
        static let card = Settings.Radius.md
        static let field = Settings.Radius.sm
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
    static let buttonHeight = Settings.Control.sm
    static let titleBarHeight = Settings.Control.lg
    static let titleBarButton = Settings.Control.sm
    /// Close and Pin sit 8 in, concentric with the panel's 22 corner
    /// (DESIGN.md, Host panels).
    static let titleBarInset = Settings.Space.s2
    /// A Host panel's lane for text and controls; surfaces sit in
    /// `panelSurfaceInset` (DESIGN.md, Host panels).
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

    // MARK: Type

    enum Font {
        static let windowTitle = TextStyle.windowTitle.nsFont(scale: 1)
        static let body = TextStyle.body.nsFont(scale: 1)
        static let bodyEmphasis = TextStyle.bodyEmphasis.nsFont(scale: 1)
        static let secondary = TextStyle.secondary.nsFont(scale: 1)
        static let sectionLabel = TextStyle.sectionLabel.nsFont(scale: 1)
        static let mono = TextStyle.mono.nsFont(scale: 1)
        static let sheetTitle = TextStyle.sheetTitle.nsFont(scale: 1)
    }

    /// The same type, for Settings, where Text Size scales it
    /// (`nsFont(scale:)`, or `hostFont(_:)` in SwiftUI).
    enum TextStyle {
        static let windowTitle = Settings.Font.cta
        static let body = HostTextStyle(size: 13)
        static let bodyEmphasis = HostTextStyle(size: 13, weight: .semibold)
        static let secondary = HostTextStyle(size: 12)
        static let sectionLabel = HostTextStyle(size: 11, weight: .semibold)
        static let mono = HostTextStyle(size: 12, design: .monospaced)
        static let sheetTitle = Settings.Font.pageTitle
        /// Between the lines of text that wraps: 12/17 and 13/18.
        static let wrappedLineSpacing: CGFloat = 2
    }

    // MARK: Colour

    /// Spinnet has one accent: the macOS accent colour. It tints template
    /// icons on the Menu and the controls of Host windows.
    static var accent: NSColor { .controlAccentColor }

    /// Status colours, only on dots and glyphs that report a state.
    enum Status {
        static let done = NSColor.systemGreen
        static let needsAttention = NSColor.systemOrange
        static let failed = NSColor.systemRed
        static let ongoing = NSColor.controlAccentColor
        /// A line that says what does not work, and the glyph before it.
        static let warningText = dynamic(light: 0x9A4A00, dark: 0xFFB454)
        static let warningGlyph = dynamic(light: 0xD96A00, dark: 0xFF9500)
    }

    /// A quiet neutral fill for controls and wells: 6–8% of the label colour.
    /// The label colour keeps its own translucency, scaled by `opacity`, as
    /// SwiftUI's `Color.primary.opacity(_:)` drew it.
    static func quietFill(_ opacity: Double = 0.07) -> NSColor { faded(.labelColor, opacity) }

    /// `color` as SwiftUI's `opacity(_:)` draws it: resolved for each
    /// appearance, keeping its own translucency, scaled by `opacity`.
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
    /// Text drawn straight on glass (the Glass layers board): a 2-point
    /// shadow 0.5 below, black at 32% on dark glass and white at 45% on
    /// light; none under Reduce Transparency, where the glass is opaque.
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
    /// The two above as a test asks for them, whatever this Mac is set to.
    static var displayOptions: (reduceTransparency: Bool, increaseContrast: Bool)?

    /// A colour with a Light and a Dark value, resolved by the drawing
    /// view's appearance.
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

    /// The Settings window's foundations, from the Liquid Glass Design
    /// Spec (github.com/Duoasa/Liquid-Glass-Design-Spec, tokens.json):
    /// only these radii, control heights, spacings and type sizes are used
    /// in Settings. Nested corners are concentric: inner = outer − inset.
    enum Settings {
        enum Radius {
            /// Sidebar selection, thumbnails: DESIGN.md's `rounded.xs`.
            static let iconWell: CGFloat = 8
            static let xs: CGFloat = 8
            /// Compact buttons, status pills, segmented thumbs, fields.
            static let sm: CGFloat = 10
            /// Grouped cards and segmented tracks.
            static let md: CGFloat = 12
            /// The sidebar foot card: the window's 24 less its 10 inset.
            static let lg: CGFloat = 14
            static let xl: CGFloat = 16
            /// Live preview containers (the Menu and Appearance stage) and
            /// floating panels.
            static let x2l: CGFloat = 22
            static let x3l: CGFloat = 24
        }

        /// The only control heights.
        enum Control {
            static let xs: CGFloat = 20
            static let sm: CGFloat = 28
            static let md: CGFloat = 36
            static let lg: CGFloat = 44
        }

        /// The spacing ladder: 4 / 8 / 10 / 12 / 16 / 20 / 24 / 32.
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

        /// The eight-step type scale, scaled by Text Size.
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
            /// The page title in the window's 52-point header.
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
        /// Under a section label, less than half of what separates two groups.
        static let sectionHeadingGap = Space.s1
        /// DESIGN.md, Footer strip: 36 high.
        static let footerHeight = Control.md
        static let sidebarFootHeight: CGFloat = 52
        static let sidebarBadgeRing = dynamic(light: 0xF8F8FA, dark: 0x292B30)

        /// The window's shape: a native sidebar beside the page, under a
        /// 52-point header that holds the window buttons and page title.
        /// Wide enough for Privacy & Permissions on one line at 13 pt.
        static let sidebarWidth: CGFloat = 220
        static let headerHeight: CGFloat = 52
        /// The widest a page's column of cards grows.
        static let columnWidth: CGFloat = 560
        /// The column beside the stage on the Menu and Appearance pages,
        /// 20 from the window's right edge and 16 from the stage.
        static let sideColumnWidth: CGFloat = 392
        /// How far the stage sits in from the detail edges.
        static let stageInset: CGFloat = 10
        static let stageColumnContentTop: CGFloat = 56
        static let stageColumnTitleTop: CGFloat = 22
        /// DESIGN.md, Pane title: 20 apart.
        /// DESIGN.md, the grid: inside a control a glyph sits 4 from its own
        /// label. A pop-up button's icon, value and chevron sit 4 apart, 8 in.
        static let glyphGap = Space.s1
        /// A title to its subtitle or detail line under it (the grid).
        static let subtitleGap: CGFloat = 2
        static let popUpGap = Space.s1
        /// Library and Marketplace card header rows: icon tile, badges, More.
        static let cardHeaderGap = Space.s2
        /// The Configuration sheet's sections sit 16 apart; Appearance's 20.
        static let configurationStackGap = Space.s4
        static let appearanceSectionGap = Space.s5
        /// A Visual Choice Tile and its label sit 8 apart.
        static let themeTileLabelGap = Space.s2
        /// The Marketplace details header: badge, names, action 12 apart.
        static let marketplaceHeaderGap = Space.s3
        static let popUpPadding = Space.s2
        static let paneTitleGap = Space.s5
        static let paneTitleHeight: CGFloat = 20
        /// DESIGN.md, Stage control: the white veil and its hairline edge.
        static func stageControlVeil(dark: Bool) -> CGFloat { dark ? 0.10 : 0.28 }
        static func stageControlEdge(dark: Bool) -> CGFloat { dark ? 0.18 : 0.55 }
        static let stageTextShadowOpacity: Float = 0.45
        static let stageTextShadowRadius: CGFloat = 2
        static let stageTextShadowDrop: CGFloat = 0.5
        static let historyDividerHeight: CGFloat = 16
        static let themeTilePictureHeight: CGFloat = 52
        /// DESIGN.md, Visual Choice Tile: the picture, radius 6, inside 4
        /// padding, so the 10 frame stays concentric.
        static let themeTilePadding = Space.s1
        static let themeTilePictureRadius: CGFloat = 6
        static let themeTileSelectionWidth: CGFloat = 1.5
        static let themeTileSelectionOpacity: CGFloat = 0.72
        static let libraryUpdateButtonWidth: CGFloat = 90
        static let libraryUpdateBlockHeight: CGFloat = 52
        static let disabledStageControlOpacity: CGFloat = 0.35
        static let draggedPluginCardOpacity: CGFloat = 0.4
        /// A Plugin in the Marketplace's list: its name over two lines.
        static let marketplaceRowHeight: CGFloat = 60
        static let marketplaceRowGap: CGFloat = 2
        /// Over the line that says a search found nothing.
        static let emptySearchTop: CGFloat = 84
        static let librarySearchWidth: CGFloat = 200
        static let marketplaceSearchWidth: CGFloat = 260
        static let marketplaceSortWidth: CGFloat = 96
        static let marketplaceDetailsBadge: CGFloat = 56
        static let configurationSheetSize = NSSize(width: 520, height: 478)
        static let pluginSheetWidth: CGFloat = 600
        static let selectedCardRing: CGFloat = 2
        static let columnSectionGap = Space.s4
        static let popUpMenuMinimumWidth: CGFloat = 184
        static var buttonGlass: (NSColor, NSColor?) {
            (Chrome.glass(0.96), dynamic(light: 0xF7F7F9, dark: 0x2A2C34, lightAlpha: 0.92, darkAlpha: 0.98))
        }
        /// A Plugin card in the Library grid.
        static let pluginCard = NSSize(width: 192, height: 96)
        /// The 0.5-point hairline inside and around single-layer cards.
        static let hairline: CGFloat = 0.5
        /// DESIGN.md, Two-button capsule: two 36-wide buttons.
        static let navigationButtonWidth = Control.md
        static let switchSize = NSSize(width: 52, height: 24)

        /// Segment tracks, search fields and chips at rest: Label at 5%.
        static let fill = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.05)
        /// A grouped card's fill: one quiet layer, no glass, no shadow.
        static let cardFill = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.035, darkAlpha: 0.05)
        /// The card outline and the dividers between its rows; the
        /// increased-contrast stroke when the system asks for it.
        static var cardLine: NSColor {
            increaseContrast ? dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.30, darkAlpha: 0.30)
                : dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.08)
        }
    }

    /// The Settings window's colours: the system's own label and fill
    /// colours, so Light and Dark follow macOS.
    enum Chrome {
        static let window = NSColor.windowBackgroundColor
        /// Hairlines and rings: black in Light, white in Dark.
        static func line(_ opacity: Double) -> NSColor {
            dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: opacity, darkAlpha: opacity * 0.8)
        }
        /// Wells and quiet fills: black in Light, white in Dark.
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
        /// Glass panels on the stage: white at `opacity` in Light.
        static func glass(_ opacity: Double) -> NSColor {
            dynamic(light: 0xFFFFFF, dark: 0x2A2C34, lightAlpha: opacity, darkAlpha: min(1, opacity + 0.06))
        }
        /// The 1-point white line along a raised surface's top edge.
        static let highlight = dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.85, darkAlpha: 0.08)
        static let shadow = dynamic(light: 0x142850, dark: 0x000000, lightAlpha: 1, darkAlpha: 1)
    }

    /// The prominent fill of selected navigation rows and default buttons:
    /// the accent, lighter at the top (#2F86FF over #0A6CF0 for Blue).
    static var accentGradient: (top: NSColor, bottom: NSColor) {
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        let top = accent.blended(withFraction: 0.16, of: .white) ?? accent
        return (top, accent)
    }

    /// The shadow colour under accent fills: a darker accent.
    static var accentShadow: NSColor {
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        return accent.blended(withFraction: 0.25, of: .black) ?? accent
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

    /// Stiffness and damping for a `CASpringAnimation` with unit mass,
    /// derived from response and damping fraction as SwiftUI does.
    var caSpring: (stiffness: CGFloat, damping: CGFloat) {
        let omega = 2 * Double.pi / response
        return (CGFloat(omega * omega), CGFloat(2 * dampingFraction * omega))
    }
}

/// A critically damped or under-damped spring, for views that work out
/// their own motion (the Menu, the Open Menu panel). Where it is at any
/// later moment comes from its closed form, so a motion can be stepped frame
/// by frame or handed whole to Core Animation. It keeps its velocity across
/// retargets, so a motion reversed mid-flight continues without a jolt.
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

    /// The distance from the target nobody sees any more.
    private static let tolerance: CGFloat = 0.0005

    var isSettled: Bool { abs(target - value) < Self.tolerance && abs(velocity) < 0.001 }

    /// Jumps to `value` with no motion.
    mutating func reset(to value: CGFloat) {
        self.value = value
        target = value
        velocity = 0
    }

    /// Advances by `dt` seconds.
    mutating func step(_ dt: CGFloat) {
        (value, velocity) = state(after: dt)
        if isSettled { value = target; velocity = 0 }
    }

    /// The value and velocity `seconds` from now. Under Reduce Motion the
    /// value moves linearly over 120 ms instead; who asks for many moments
    /// at once looks that setting up once.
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

    /// How long the spring moves before it stays at its target for good.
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

    /// The closed form's terms: how fast the swing dies away, its frequency
    /// (0 when critically damped), and its two amplitudes.
    private var terms: (decayRate: CGFloat, frequency: CGFloat, start: CGFloat, push: CGFloat) {
        let omega = 2 * CGFloat.pi / CGFloat(motion.response), damping = CGFloat(motion.dampingFraction)
        let start = value - target, decayRate = damping * omega
        guard damping < 1 else { return (omega, 0, start, velocity + omega * start) }
        let frequency = omega * (1 - damping * damping).squareRoot()
        return (decayRate, frequency, start, (velocity + decayRate * start) / frequency)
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
                // The lightest material: a veil over it sets the colour.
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
