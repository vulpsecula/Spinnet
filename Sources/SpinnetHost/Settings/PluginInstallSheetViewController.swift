import AppKit
import SpinnetCore

final class PluginInstallSheetViewController: HostViewController {
    private let installation: PendingPluginInstallation
    private let onCancel: () -> Void
    private let onInstall: () -> Void
    private let appearance: MenuAppearanceModel?

    init(installation: PendingPluginInstallation, appearance: MenuAppearanceModel? = nil,
         onCancel: @escaping () -> Void, onInstall: @escaping () -> Void) {
        self.installation = installation
        self.appearance = appearance
        self.onCancel = onCancel
        self.onInstall = onInstall
        super.init(nibName: nil, bundle: nil)
        if let appearance { observe(appearance) }
    }

    convenience init(model: SettingsWindowModel, installation: PendingPluginInstallation) {
        self.init(installation: installation, appearance: model.appearance,
                  onCancel: model.menuEditor.cancelPendingInstallation,
                  onInstall: model.menuEditor.confirmPendingInstallation)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        let review = installation.review
        let manifest = review.manifest
        let hasAccess = !review.requestedAccess.isEmpty
        var header: [NSView] = [pluginSheetLabel(localized("Install \(manifest.name)?"), .title)]
        if hasAccess {
            header += [
                pluginSheetLabel(localized("Installing allows \(manifest.name) to use:"), .subheadline),
                PluginSheetStack(review.requestedAccess.map {
                    PluginSheetSymbolLabel($0.localizedTitle, symbol: "checkmark.shield")
                }, spacing: 4)
            ]
        }

        var details: [NSView] = []
        if !review.unmetPrerequisites.isEmpty {
            details.append(pluginSheetLabel(localized("You can still install this Plugin."), .subheadlineEmphasis))
            details += review.unmetPrerequisites.map {
                PluginSheetSymbolLabel($0.localizedInstallationNote, symbol: "exclamationmark.circle",
                                       typography: .callout, color: .secondaryLabelColor)
            }
        }
        details.append(PluginAccessDisclosureView(manifest: manifest, showsDecisions: false))
        var footer: [NSView] = []
        if hasAccess {
            footer.append(pluginSheetLabel(localized("You can revoke access later in Plugin Settings."),
                                           .caption, color: .secondaryLabelColor))
        }
        footer.append(PluginSheetRow([
            PluginSheetButton(localized("Cancel"), shortcut: .cancel, action: onCancel),
            PluginSheetRow.spacer(),
            PluginSheetButton(localized("Install"), shortcut: .defaultAction, action: onInstall)
        ]))
        view = PluginSheetContentView(height: 560, header: header,
                                      document: PluginSheetStack(details, spacing: 12), footer: footer)
        applyModelState()
    }

    override func applyModelState() {
        if let appearance {
            view.updateHostEnvironment { $0.textScale = CGFloat(appearance.textScale) }
        }
    }
}

/// System typography is independent of the Host text scale.
enum PluginSheetTypography {
    case title, headline, subheadline, subheadlineEmphasis, callout, caption, caption2

    @MainActor static let textLayout = NSLayoutManager()

    var font: NSFont {
        switch self {
        case .title: .systemFont(ofSize: 17, weight: .semibold)
        case .headline: .systemFont(ofSize: 13, weight: .bold)
        case .subheadline: .systemFont(ofSize: 11)
        case .subheadlineEmphasis: .systemFont(ofSize: 11, weight: .semibold)
        case .callout: .systemFont(ofSize: 12)
        case .caption: .systemFont(ofSize: 10)
        case .caption2: .systemFont(ofSize: 10)
        }
    }
}

func pluginSheetLabel(_ text: String, _ typography: PluginSheetTypography? = nil,
                      color: NSColor = .labelColor) -> HostLabel {
    let label = HostLabel(text, color: color)
    if let typography {
        label.attributedText = NSAttributedString(string: text, attributes: [.font: typography.font])
        if typography == .caption2 { label.tracking = 0.11 }
    }
    return label
}

/// SwiftUI's wrapping text pushes a word onto a last line that would
/// otherwise contain just the final word.
final class PluginSheetParagraph: HostView, PluginSheetMeasuring {
    private let label: HostLabel
    private let ruler: HostLabel
    private let typography: PluginSheetTypography
    private var measured: (width: CGFloat, size: NSSize)?

    var text: String {
        didSet {
            guard oldValue != text else { return }
            label.attributedText = NSAttributedString(string: text, attributes: [.font: typography.font])
            measured = nil
            needsLayout = true
        }
    }

    init(_ text: String, typography: PluginSheetTypography, color: NSColor = .secondaryLabelColor) {
        self.text = text
        self.typography = typography
        label = pluginSheetLabel(text, typography, color: color)
        ruler = pluginSheetLabel("", typography)
        super.init()
        ruler.isHidden = true
        ruler.accessibilityKind = .hidden
        addSubview(ruler)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func size(forWidth width: CGFloat) -> NSSize {
        if let measured, measured.width == width { return measured.size }
        let size = label.size(forWidth: width)
        let words = text.split(whereSeparator: \.isWhitespace)
        guard width.isFinite, words.count >= 3, let last = words.last else { return size }
        let prefix = text[..<last.startIndex].trimmingCharacters(in: .whitespaces)
        guard !prefix.hasSuffix("\n") else { return size }
        ruler.attributedText = NSAttributedString(string: prefix, attributes: [.font: typography.font])
        guard ruler.size(forWidth: width).height < size.height else { return size }
        let earlier = text[..<words[words.count - 2].startIndex].trimmingCharacters(in: .whitespaces)
        ruler.attributedText = NSAttributedString(string: earlier, attributes: [.font: typography.font])
        let prefixWidth = ruler.size(forWidth: width).width
        // A wrapped Text frame includes the break space on its longest line.
        let shortened = prefixWidth + pixelRounded(typography.font.pointSize * 0.27, .up)
        let balanced = label.size(forWidth: min(width, shortened))
        let accepted = balanced.height == size.height ? balanced : size
        measured = (width, accepted)
        return accepted
    }

    func firstBaseline(forWidth width: CGFloat) -> CGFloat { label.firstBaseline(forWidth: width) }

    override func layout() {
        super.layout()
        label.frame = NSRect(origin: .zero, size: bounds.size)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        measured = nil
        superview?.needsLayout = true
    }
}

@MainActor
protocol PluginSheetMeasuring: NSView {
    func size(forWidth width: CGFloat) -> NSSize
    func firstBaseline(forWidth width: CGFloat) -> CGFloat
}

extension HostLabel: PluginSheetMeasuring {}

extension PluginSheetMeasuring {
    func firstBaseline(forWidth width: CGFloat) -> CGFloat { size(forWidth: width).height }
}

@MainActor
private extension NSView {
    func pluginSheetSize(_ width: CGFloat) -> NSSize {
        if let measured = self as? PluginSheetMeasuring { return measured.size(forWidth: width) }
        let intrinsic = intrinsicContentSize
        return NSSize(width: min(width, max(0, intrinsic.width)), height: max(0, intrinsic.height))
    }

    func pluginSheetBaseline(_ width: CGFloat) -> CGFloat {
        if let measured = self as? PluginSheetMeasuring { return measured.firstBaseline(forWidth: width) }
        return pluginSheetSize(width).height
    }
}

/// Width-driven stacks for the sheets' wrapping labels and scroll documents.
class PluginSheetStack: HostView, PluginSheetMeasuring {
    private var sheetAccessibilityRole: NSAccessibility.Role?

    override func setAccessibilityRole(_ role: NSAccessibility.Role?) {
        sheetAccessibilityRole = role
        super.setAccessibilityRole(role)
    }

    override func accessibilityRole() -> NSAccessibility.Role? { sheetAccessibilityRole }

    private(set) var items: [NSView] = []
    let spacing: CGFloat
    let padding: CGFloat
    private let fill: NSColor?
    private let radius: CGFloat
    var topInset: CGFloat
    private let bottomInset: CGFloat
    private let fillsWidth: Bool
    /// Side padding when it differs from `padding` (leading, trailing).
    var sidePadding: (leading: CGFloat, trailing: CGFloat)? { didSet { invalidateSheetLayout() } }
    /// The least height, padding included.
    var minimumHeight: CGFloat = 0 { didSet { invalidateSheetLayout() } }

    init(_ items: [NSView] = [], spacing: CGFloat, padding: CGFloat = 0,
         fill: NSColor? = nil, radius: CGFloat = 0, topInset: CGFloat = 0, bottomInset: CGFloat = 0,
         fillsWidth: Bool = false) {
        self.spacing = spacing
        self.padding = padding
        self.fill = fill
        self.radius = radius
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.fillsWidth = fillsWidth
        super.init()
        replaceItems(items)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    static var disclosureFill: NSColor { HostStyle.faded(.quaternaryLabelColor, 0.3) }
    /// A disclosure box holds its content 12 in (the grid).
    static let disclosurePadding = HostStyle.Settings.Space.s3

    func replaceItems(_ newItems: [NSView]) {
        if !items.elementsEqual(newItems, by: { $0 === $1 }) {
            for item in items where !newItems.contains(where: { $0 === item }) {
                item.removeFromSuperview()
            }
            for item in newItems where item.superview !== self { addSubview(item) }
            items = newItems
        }
        invalidateSheetLayout()
    }

    func invalidateSheetLayout() {
        invalidateIntrinsicContentSize()
        var ancestor: NSView? = self
        while let view = ancestor {
            view.needsLayout = true
            ancestor = view.superview
        }
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        invalidateSheetLayout()
    }

    override func updateLayerColors() {
        layer?.backgroundColor = fill?.cgColor
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
    }

    override var intrinsicContentSize: NSSize {
        size(forWidth: bounds.width > 0 ? bounds.width : .infinity)
    }

    func size(forWidth width: CGFloat) -> NSSize { measure(width: width, place: false) }

    func firstBaseline(forWidth width: CGFloat) -> CGFloat {
        padding + topInset + (items.first(where: { !$0.isHidden })?.pluginSheetBaseline(max(1, width - 2 * padding)) ?? 0)
    }

    override func layout() {
        super.layout()
        _ = measure(width: bounds.width, place: true)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.width != newSize.width
        super.setFrameSize(newSize)
        if changed { invalidateIntrinsicContentSize() }
    }

    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: items.filter { !$0.isHidden })
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return accessibilityChildren()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    func advance(after item: NSView, height: CGFloat) -> CGFloat { height }

    private func measure(width: CGFloat, place: Bool) -> NSSize {
        let sides = sidePadding ?? (padding, padding)
        let available = max(1, width - sides.leading - sides.trailing)
        var widest: CGFloat = 0
        var y = padding + topInset
        for (index, item) in items.filter({ !$0.isHidden }).enumerated() {
            if index > 0 { y += spacing }
            let size = item.pluginSheetSize(available)
            if place {
                let top = pixelRounded(y)
                item.frame = NSRect(x: sides.leading, y: top, width: size.width,
                                    height: pixelRounded(y + size.height) - top)
            }
            widest = max(widest, size.width)
            y += advance(after: item, height: size.height)
        }
        let usedWidth = fillsWidth && width.isFinite ? width : min(width, widest + sides.leading + sides.trailing)
        return NSSize(width: usedWidth, height: max(minimumHeight, y + padding + pixelRounded(bottomInset, .up)))
    }
}

/// Horizontal alignment for controls, including the form's first-baseline rows.
class PluginSheetRow: HostView, PluginSheetMeasuring {
    private var sheetAccessibilityRole: NSAccessibility.Role?

    override func setAccessibilityRole(_ role: NSAccessibility.Role?) {
        sheetAccessibilityRole = role
        super.setAccessibilityRole(role)
    }

    override func accessibilityRole() -> NSAccessibility.Role? { sheetAccessibilityRole }

    enum Width {
        case ideal
        case fixed(CGFloat)
        case remaining
        case fittingRemaining
    }

    private let views: [(NSView, Width)]
    private let spacing: CGFloat
    private let baselineAligned: Bool

    init(_ views: [(NSView, Width)], spacing: CGFloat = 8, baselineAligned: Bool = false) {
        self.views = views
        self.spacing = spacing
        self.baselineAligned = baselineAligned
        super.init()
        for (view, _) in views { addSubview(view) }
    }

    convenience init(_ views: [NSView], spacing: CGFloat = 8) {
        self.init(views.map { ($0, $0 is PluginSheetSpacer ? .remaining : .ideal) }, spacing: spacing)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    static func spacer() -> NSView { PluginSheetSpacer(frame: .zero) }

    override var intrinsicContentSize: NSSize {
        size(forWidth: bounds.width > 0 ? bounds.width : .infinity)
    }

    func size(forWidth width: CGFloat) -> NSSize { measure(width: width, place: false).size }

    func firstBaseline(forWidth width: CGFloat) -> CGFloat { measure(width: width, place: false).baseline }

    override func layout() {
        super.layout()
        _ = measure(width: bounds.width, place: true)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.width != newSize.width
        super.setFrameSize(newSize)
        if changed { invalidateIntrinsicContentSize() }
    }

    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: views.map(\.0).filter { !$0.isHidden })
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return accessibilityChildren()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    private func measure(width: CGFloat, place: Bool) -> (size: NSSize, baseline: CGFloat) {
        let visible = views.filter { !$0.0.isHidden }
        let gaps = CGFloat(max(0, visible.count - 1)) * spacing
        let idealWidths: [CGFloat?] = visible.map { view, policy in
            switch policy {
            case .ideal: view.pluginSheetSize(width).width
            case .fixed(let points): points
            case .remaining, .fittingRemaining: nil
            }
        }
        let total = idealWidths.compactMap { $0 }.reduce(gaps, +)
        let flexibleCount = idealWidths.filter { $0 == nil }.count
        let share = flexibleCount > 0 ? max(0, width - total) / CGFloat(flexibleCount) : 0
        let unlimited = !width.isFinite
        let sizes = zip(visible, idealWidths).map { entry, ideal in
            let view = entry.0
            let available = ideal ?? (unlimited ? width : share)
            let size = view.pluginSheetSize(max(1, available))
            let hugsContent = if case .fittingRemaining = entry.1 { true } else { false }
            let usedWidth = (ideal == nil && unlimited) || hugsContent ? size.width : available
            return NSSize(width: usedWidth, height: size.height)
        }
        let baselines = zip(visible, sizes).map { $0.0.pluginSheetBaseline($1.width) }
        let baseline = baselines.max() ?? 0
        let height = baselineAligned
            ? baseline + (zip(sizes, baselines).map { $0.height - $1 }.max() ?? 0)
            : (sizes.map(\.height).max() ?? 0)
        var x: CGFloat = 0
        for (index, entry) in visible.enumerated() {
            let size = sizes[index]
            if place {
                let y = baselineAligned ? baseline - baselines[index] : (height - size.height) / 2
                let left = pixelRounded(x)
                let top = pixelRounded(y, baselineAligned ? .toNearestOrAwayFromZero : .toNearestOrEven)
                entry.0.frame = NSRect(x: left, y: top,
                                       width: max(0, pixelRounded(x + size.width) - left), height: size.height)
            }
            x += size.width + spacing
        }
        let centeredBaseline = baselines.first.map { $0 + (height - sizes[0].height) / 2 } ?? 0
        return (NSSize(width: max(0, x - spacing), height: height), baselineAligned ? baseline : centeredBaseline)
    }
}

private final class PluginSheetSpacer: NSView, PluginSheetMeasuring {
    func size(forWidth width: CGFloat) -> NSSize { .zero }
}

/// The sheets share a fixed frame, with just the middle portion scrolling.
final class PluginSheetContentView: HostView {
    private let size: NSSize
    private let header: PluginSheetStack
    private let footer: PluginSheetStack
    private let scroll = NSScrollView()
    private let document: PluginSheetStack

    init(height: CGFloat, header: [NSView], document: PluginSheetStack, footer: [NSView]) {
        size = NSSize(width: 600, height: height)
        // The title's system style reserves half a point more under the
        // glyphs, rounded up to the pixel grid: 1 pt at 1x, 0.5 pt at 2x.
        let title = PluginSheetStack(Array(header.prefix(1)), spacing: 0, bottomInset: 0.5)
        self.header = PluginSheetStack([title] + header.dropFirst(), spacing: 16)
        self.footer = PluginSheetStack(footer, spacing: 16)
        self.document = document
        super.init()
        frame.size = size
        scroll.drawsBackground = false
        scroll.verticalScroller = HostScroller()
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.documentView = document
        for child in [self.header, scroll, self.footer] { addSubview(child) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { size }

    override func layout() {
        super.layout()
        let width = max(1, bounds.width - 48)
        let top = header.size(forWidth: width).height
        let bottom = footer.size(forWidth: width).height
        header.frame = NSRect(x: 24, y: 24, width: width, height: top)
        footer.frame = NSRect(x: 24, y: bounds.height - 24 - bottom, width: width, height: bottom)
        scroll.frame = NSRect(x: 24, y: 40 + top, width: width, height: max(0, bounds.height - 80 - top - bottom))
        document.setFrameSize(NSSize(width: width, height: document.size(forWidth: width).height))
    }
}

class PluginSheetButton: NSButton, PluginSheetMeasuring, HostEnvironmentReading {
    enum Shortcut { case cancel, defaultAction }

    var run: () -> Void
    private var spokenTitle: String?
    private let shortcut: Shortcut?
    private let borderless: Bool
    private var symbolName: String?
    var spokenHelp: String?

    init(_ title: String, symbol: String? = nil, borderless: Bool = false,
         size: NSControl.ControlSize = .regular, shortcut: Shortcut? = nil, action: @escaping () -> Void) {
        run = action
        self.shortcut = shortcut
        self.borderless = borderless
        super.init(frame: .zero)
        self.title = title
        focusRingType = .none
        isBordered = !borderless
        bezelStyle = .rounded
        controlSize = size
        font = .systemFont(ofSize: NSFont.systemFontSize(for: size))
        if let symbol { setSymbol(symbol) }
        target = self
        self.action = #selector(invoke)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityChildren([])
        keyEquivalentModifierMask = []
        if shortcut == .defaultAction { keyEquivalent = "\r" }
    }

    convenience init(title: String, label: String, hint: String? = nil, size: NSControl.ControlSize = .regular,
                     action: @escaping () -> Void) {
        self.init(title, size: size, action: action)
        nameForAccessibility(label)
        cell?.setAccessibilityTitle("")
        updateHint(hint)
    }

    func updateHint(_ hint: String?) {
        spokenHelp = hint
        setAccessibilityHelp(hint)
        cell?.setAccessibilityHelp(hint)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func setSymbol(_ name: String) {
        symbolName = name
        hostEnvironmentDidChange()
    }

    func hostEnvironmentDidChange() {
        guard borderless else { return }
        font = HostStyle.TextStyle.body.nsFont(scale: hostEnvironment.textScale)
        if let symbolName {
            image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: font?.pointSize ?? 13, weight: .regular))
            imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }
        invalidateIntrinsicContentSize()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hostEnvironmentDidChange()
    }

    func nameForAccessibility(_ title: String) {
        spokenTitle = title
        setAccessibilityLabel(title)
        cell?.setAccessibilityLabel(title)
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { nil }
    override func accessibilityLabel() -> String? { spokenTitle ?? title }
    override func accessibilityHelp() -> String? { spokenHelp ?? toolTip }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        if borderless, imagePosition == .imageOnly, let image {
            // The cell measures the alignment rectangle, which can be shorter
            // than the symbol's ink. Give the glyph room to draw past it.
            size.height = max(size.height, image.size.height)
        }
        return size
    }

    override func accessibilityFrame() -> NSRect {
        guard borderless, let symbolName else { return settingsAccessibilityFrame }
        let scale = hostEnvironment.textScale
        let size: NSSize
        let centerOffset: CGFloat
        switch symbolName {
        case "eye", "eye.slash":
            size = NSSize(width: pixelRounded(17.5 + (scale - 1) * 18),
                          height: pixelRounded(symbolName == "eye" ? 11 * scale : 14 + (scale - 1) * 13))
            centerOffset = symbolName == "eye" ? 0.25 : 0
        case "chevron.up", "chevron.down":
            size = NSSize(width: pixelRounded(11.5 + (scale - 1) * 11),
                          height: pixelRounded(6.5 + (scale - 1) * 6))
            centerOffset = 0
        case "pencil":
            let side = pixelRounded(10.5 + (scale - 1) * 10)
            size = NSSize(width: side, height: side)
            centerOffset = 0
        case "minus.circle":
            size = NSSize(width: pixelRounded(13 * scale), height: pixelRounded(13 * scale))
            centerOffset = 0
        default:
            size = bounds.size
            centerOffset = 0
        }
        let x = pixelRounded((bounds.width - size.width) / 2)
        let top = pixelRounded((bounds.height - size.height) / 2 + centerOffset, .toNearestOrEven)
        let rect = NSRect(x: x, y: isFlipped ? top : bounds.height - top - size.height, width: size.width, height: size.height)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .description: return accessibilityLabel()
        case .help: return accessibilityHelp()
        case .role: return NSAccessibility.Role.button.rawValue
        case .title, .value: return nil
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    func size(forWidth width: CGFloat) -> NSSize {
        let size = intrinsicContentSize
        return NSSize(width: min(width, size.width), height: size.height)
    }

    func firstBaseline(forWidth width: CGFloat) -> CGFloat {
        let height = size(forWidth: width).height
        return pixelRounded(height / 2 + 4, .toNearestOrEven)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !isHiddenOrHasHiddenAncestor else { return false }
        if shortcut == .cancel, event.charactersIgnoringModifiers == "\u{1b}",
           event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
           !isHiddenOrHasHiddenAncestor, isEnabled {
            if !event.isARepeat { performClick(nil) }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    @objc private func invoke() {
        guard isEnabled else { return }
        run()
    }
}

final class PluginSheetSymbolLabel: HostView, PluginSheetMeasuring {
    private let label: HostLabel
    private let icon: PluginSheetSymbol
    private let typography: PluginSheetTypography?
    private let symbol: String

    init(_ text: String, symbol: String, typography: PluginSheetTypography? = nil,
         style: HostTextStyle = HostStyle.TextStyle.body, color: NSColor = .labelColor) {
        self.symbol = symbol
        self.typography = typography
        label = pluginSheetLabel(text, typography, color: color)
        label.style = style
        icon = PluginSheetSymbol(symbol, font: typography?.font, style: style, color: color)
        super.init()
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(text)
        label.accessibilityKind = .hidden
        addSubview(icon)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    var text: String {
        get { label.text }
        set {
            if let typography {
                label.attributedText = NSAttributedString(string: newValue, attributes: [.font: typography.font])
            } else {
                label.text = newValue
            }
            setAccessibilityValue(newValue)
            needsLayout = true
        }
    }

    private var textX: CGFloat { icon.intrinsicContentSize.width + 8 }
    private var hasSingleLineWarning: Bool {
        symbol == "exclamationmark.triangle" && typography == nil && hostEnvironment.textScale <= 1
    }

    // The warning balances a half-point optical inset against its first line.
    // Only the part missed by the backing grid adds height.
    private var warningInset: CGFloat {
        typography == .caption || hasSingleLineWarning ? pixelRounded(0.5) - 0.5 : 0
    }

    func size(forWidth width: CGFloat) -> NSSize {
        let text = label.size(forWidth: max(1, width - textX))
        let labelSpacing = hasSingleLineWarning ? 2 * warningInset : warningInset
        return NSSize(width: textX + text.width, height: max(icon.intrinsicContentSize.height, text.height) + labelSpacing)
    }

    func firstBaseline(forWidth width: CGFloat) -> CGFloat {
        label.firstBaseline(forWidth: max(1, width - textX))
    }

    override func layout() {
        super.layout()
        let symbol = icon.intrinsicContentSize
        let text = label.size(forWidth: max(1, bounds.width - textX))
        let firstLine = max(1, label.size(forWidth: .infinity).height == text.height ? text.height : firstBaseline(forWidth: bounds.width) + 3)
        let shieldOffset: CGFloat = self.symbol == "checkmark.shield" && hostEnvironment.textScale <= 1 ? 1 : 0
        let y = pixelRounded((firstLine - symbol.height) / 2 + shieldOffset, .toNearestOrEven)
        icon.frame = NSRect(x: 0, y: y, width: symbol.width, height: symbol.height)
        label.frame = NSRect(x: textX, y: pixelRounded(warningInset), width: text.width, height: text.height)
    }

    override func accessibilityFrame() -> NSRect {
        let start = icon.intrinsicContentSize.width >= 15 ? pixelRounded(1.5) : 1
        let rect = NSRect(x: start, y: 0, width: max(0, bounds.width - start), height: bounds.height - warningInset)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.staticText.rawValue
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityChildren() -> [Any]? { [] }
}

final class PluginSheetSymbol: NSImageView, HostEnvironmentReading {
    private let name: String
    var accessibilityName: String? {
        didSet { setAccessibilityElement(accessibilityName != nil) }
    }
    private let fixedFont: NSFont?
    private let style: HostTextStyle

    init(_ name: String, font: NSFont? = nil, style: HostTextStyle = HostStyle.TextStyle.body,
         color: NSColor = .labelColor) {
        self.name = name
        fixedFont = font
        self.style = style
        super.init(frame: .zero)
        contentTintColor = color
        imageScaling = .scaleNone
        setAccessibilityElement(false)
        hostEnvironmentDidChange()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        guard let image else { return .zero }
        return NSSize(width: pixelRounded(image.alignmentRect.width), height: pixelRounded(image.size.height))
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .description: return accessibilityLabel()
        case .title, .value, .children: return nil
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityRole() -> NSAccessibility.Role? { accessibilityName == nil ? nil : .image }
    override func accessibilityLabel() -> String? { accessibilityName }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityFrame() -> NSRect {
        let inset = floor(bounds.width / 10)
        let rect = bounds.insetBy(dx: inset, dy: inset)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hostEnvironmentDidChange()
    }

    func hostEnvironmentDidChange() {
        let font = fixedFont ?? style.nsFont(scale: hostEnvironment.textScale)
        image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: font.pointSize, weight: fixedFont == PluginSheetTypography.subheadlineEmphasis.font ? .semibold : .regular))
        invalidateIntrinsicContentSize()
    }
}

final class PluginSheetPopUp: NSPopUpButton, PluginSheetMeasuring {
    var onChange: (Int) -> Void = { _ in }
    var spokenTitle: String {
        didSet { (cell as? PluginSheetPopUpCell)?.spokenTitle = spokenTitle }
    }

    init(titles: [String], label: HostLabel) {
        spokenTitle = label.text
        super.init(frame: .zero, pullsDown: false)
        focusRingType = .none
        let popUpCell = PluginSheetPopUpCell(textCell: "", pullsDown: false)
        popUpCell.spokenTitle = spokenTitle
        cell = popUpCell
        addItems(withTitles: titles)
        target = self
        action = #selector(selectionChanged)
        setAccessibilityTitleUIElement(label)
        cell?.setAccessibilityTitleUIElement(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func size(forWidth width: CGFloat) -> NSSize {
        let size = intrinsicContentSize
        return NSSize(width: min(width, size.width), height: size.height)
    }

    func firstBaseline(forWidth width: CGFloat) -> CGFloat {
        size(forWidth: width).height / 2 + 4.75
    }

    override func accessibilityLabel() -> String? { spokenTitle }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .description { return accessibilityLabel() }
        return super.accessibilityAttributeValue(attribute)
    }

    @objc private func selectionChanged() { onChange(indexOfSelectedItem) }
}

private final class PluginSheetPopUpCell: NSPopUpButtonCell {
    var spokenTitle = ""

    override func accessibilityLabel() -> String? { spokenTitle }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .description { return spokenTitle }
        return super.accessibilityAttributeValue(attribute)
    }
}

final class PluginSheetCheckBox: NSButton, PluginSheetMeasuring, HostEnvironmentReading {
    var onChange: (Bool) -> Void = { _ in }

    init(_ title: String, isConsent: Bool = false) {
        super.init(frame: .zero)
        let checkBoxCell = PluginSheetCheckBoxCell(textCell: title)
        checkBoxCell.isConsent = isConsent
        cell = checkBoxCell
        setButtonType(.switch)
        self.title = title
        font = .systemFont(ofSize: 13)
        target = self
        action = #selector(toggled)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func size(forWidth width: CGFloat) -> NSSize {
        var size = intrinsicContentSize
        if let font {
            // Leave room for the descenders of the title beside the checkbox.
            size.height = max(size.height, pixelRounded(font.ascender - font.descender + 1))
        }
        return NSSize(width: min(width, size.width), height: size.height)
    }

    /// Whether the baseline is the title's own: a line of the same text
    /// centred in the checkbox, so a checkbox beside a field title sits on
    /// its baseline as SwiftUI's Toggle does in an `HStack` aligned on
    /// `.firstTextBaseline` (13 pt down for 13 pt text, 19 pt at 150%).
    /// Off, it is the checkbox's centre plus 4 pt, which the Plugin settings
    /// form's rows match.
    var baselineFollowsTitle = false

    func firstBaseline(forWidth width: CGFloat) -> CGFloat {
        guard baselineFollowsTitle else {
            return pixelRounded(size(forWidth: width).height / 2 + 4, .toNearestOrEven)
        }
        let scale = hostEnvironment.textScale
        titleLine.updateHostEnvironment { $0.textScale = scale }
        let lineHeight = titleLine.size(forWidth: 0).height
        let height = size(forWidth: width).height
        return pixelRounded((height - lineHeight) / 2 + titleLine.firstBaseline(forWidth: 0), .toNearestOrEven)
    }

    /// A body-text line, never shown, that measures the title's baseline.
    private let titleLine = HostLabel("Xg") // Not localized: never shown; measures a body line

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hostEnvironmentDidChange()
    }

    func hostEnvironmentDidChange() {
        font = HostStyle.TextStyle.body.nsFont(scale: hostEnvironment.textScale)
        invalidateIntrinsicContentSize()
    }

    override func accessibilityFrame() -> NSRect {
        let size = size(forWidth: bounds.width)
        let rect = NSRect(x: 0, y: 0, width: size.width - 1, height: size.height)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }

    @objc private func toggled() { onChange(state == .on) }
}

private final class PluginSheetCheckBoxCell: NSButtonCell {
    var isConsent = false

    override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in controlView: NSView) -> NSRect {
        let offset: CGFloat = isConsent && controlView.hostEnvironment.textScale <= 1 ? 1 : 0
        return super.drawTitle(title, withFrame: frame.offsetBy(dx: -1, dy: controlView.isFlipped ? offset : -offset),
                               in: controlView)
    }

    override func drawImage(_ image: NSImage, withFrame frame: NSRect, in controlView: NSView) {
        let lift = controlView.pixelRounded(max(0, 4 * (controlView.hostEnvironment.textScale - 1)))
        super.drawImage(image, withFrame: frame.offsetBy(dx: 0, dy: controlView.isFlipped ? -lift : lift), in: controlView)
    }
}
