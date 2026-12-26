import AppKit
import QuartzCore

/// The App filter on view: one chip per App that copied something, under
/// the search, with All Apps first. One chip is chosen at a time. The strip
/// scrolls sideways and fades at its right edge while more chips follow.
final class ClipboardHistoryAppChips: HostView {
    static let height: CGFloat = 28
    static let gap = HostStyle.Settings.Space.s2
    static let fadeWidth: CGFloat = 72

    var onChoose: (String?) -> Void = { _ in }
    private(set) var names: [String] = []
    private(set) var chosen: String?
    private var bundleIDs: [String: String] = [:]
    private let scroll = NSScrollView()
    private let strip = FlippedStrip()
    private let fade = CAGradientLayer()
    private var chips: [ClipboardHistoryAppChip] = []

    override init() {
        super.init()
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        scroll.horizontalScrollElasticity = .allowed
        scroll.verticalScrollElasticity = .none
        scroll.documentView = strip
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
                                               name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        addSubview(scroll)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.mask = fade
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel(localized("App"))
        update(names: [], bundleIDs: [:], chosen: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: Self.height) }

    func update(names: [String], bundleIDs: [String: String], chosen: String?) {
        let chosen = chosen.flatMap { names.contains($0) ? $0 : nil }
        if names != self.names || bundleIDs != self.bundleIDs {
            self.names = names
            self.bundleIDs = bundleIDs
            chips.forEach { $0.removeFromSuperview() }
            chips = ([nil] + names.map(Optional.some)).map { name in
                let chip = ClipboardHistoryAppChip(name: name, bundleID: name.flatMap { bundleIDs[$0] })
                chip.handler = { [weak self] in self?.choose(name) }
                strip.addSubview(chip)
                return chip
            }
        }
        self.chosen = chosen
        for chip in chips { chip.isChosen = chip.name == chosen }
        setAccessibilityChildren(chips)
        needsLayout = true
    }

    /// The chips, All Apps first, for tests.
    var chipViews: [ClipboardHistoryAppChip] { chips }

    private func choose(_ name: String?) {
        guard name != chosen else { return }
        update(names: names, bundleIDs: bundleIDs, chosen: name)
        onChoose(name)
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        var x: CGFloat = 0
        for chip in chips {
            let width = chip.intrinsicContentSize.width
            chip.frame = NSRect(x: x, y: 0, width: width, height: Self.height)
            x += width + Self.gap
        }
        let contentWidth = max(0, x - Self.gap)
        strip.frame = NSRect(x: 0, y: 0, width: max(contentWidth, scroll.contentSize.width), height: Self.height)
        updateFade()
    }

    /// The strip scrolls sideways with a vertical wheel too, as a mouse has
    /// no horizontal wheel.
    override func scrollWheel(with event: NSEvent) {
        guard event.scrollingDeltaX == 0, event.scrollingDeltaY != 0, strip.frame.width > bounds.width else {
            return super.scrollWheel(with: event)
        }
        let clip = scroll.contentView
        let maxX = max(0, strip.frame.width - clip.bounds.width)
        let x = min(max(0, clip.bounds.origin.x - event.scrollingDeltaY), maxX)
        clip.scroll(to: NSPoint(x: x, y: 0))
        scroll.reflectScrolledClipView(clip)
    }

    @objc private func scrolled() { updateFade() }

    /// Fades the right edge while chips continue past it.
    private func updateFade() {
        withoutLayerActions {
            fade.frame = bounds
            let overflow = strip.frame.width - scroll.contentView.bounds.maxX
            let fading = overflow > 1 && bounds.width > Self.fadeWidth
            let start = fading ? Float((bounds.width - Self.fadeWidth) / bounds.width) : 1
            let end = fading ? Float((bounds.width - Self.fadeWidth * 0.3) / bounds.width) : 1
            fade.colors = [NSColor.black.cgColor, NSColor.black.cgColor,
                           NSColor.black.withAlphaComponent(fading ? 0.04 : 1).cgColor]
            fade.locations = [0, NSNumber(value: start), NSNumber(value: end)]
        }
    }

    private final class FlippedStrip: NSView {
        override var isFlipped: Bool { true }
    }
}

/// One App chip: a 28 high capsule on `fill` with the App's 18 pt icon of
/// radius 5 and its 12 pt name; chosen, accent at 14% with accent semibold
/// text. All Apps has no icon.
final class ClipboardHistoryAppChip: NSButton {
    let name: String?
    var handler: () -> Void = {}
    var isChosen = false { didSet { updateLook() } }
    private let icon = NSImageView()
    private let label = HostLabel(style: HostTextStyle(size: 12, weight: .medium))

    init(name: String?, bundleID: String?) {
        self.name = name
        super.init(frame: .zero)
        title = ""
        isBordered = false
        focusRingType = .none
        setButtonType(.momentaryChange)
        wantsLayer = true
        layer?.cornerRadius = ClipboardHistoryAppChips.height / 2
        layer?.cornerCurve = .continuous
        target = self
        action = #selector(choose)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.wantsLayer = true
        icon.layer?.cornerRadius = 5
        icon.layer?.masksToBounds = true
        icon.setAccessibilityElement(false)
        icon.image = bundleID.flatMap(Self.icon(bundleID:))
        icon.isHidden = name == nil || icon.image == nil
        label.text = name ?? localized("All Apps")
        label.lineLimit = 1
        label.accessibilityKind = .hidden
        addSubview(icon)
        addSubview(label)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(label.text)
        // VoiceOver reads the cell, which has no title of its own.
        cell?.setAccessibilityRole(.radioButton)
        cell?.setAccessibilityLabel(label.text)
        updateLook()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var acceptsFirstResponder: Bool { false }

    /// The 18 App icon 6 in, as a well inside the capsule, and 4 from its
    /// title (DESIGN.md, the grid).
    static let iconLeading = 6 + 18 + HostStyle.Settings.glyphGap

    /// A title with no icon sits 12 in; the title ends 12 before the edge.
    static let textInset = HostStyle.Settings.Space.s3

    override var intrinsicContentSize: NSSize {
        let leading = icon.isHidden ? Self.textInset : Self.iconLeading
        return NSSize(width: ceil(leading + label.intrinsicContentSize.width + Self.textInset),
                      height: ClipboardHistoryAppChips.height)
    }

    override func layout() {
        super.layout()
        let leading = icon.isHidden ? Self.textInset : Self.iconLeading
        icon.frame = NSRect(x: 6, y: (bounds.height - 18) / 2, width: 18, height: 18)
        let size = label.intrinsicContentSize
        label.frame = NSRect(x: leading, y: (bounds.height - size.height) / 2,
                             width: max(0, bounds.width - leading - Self.textInset), height: size.height)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateLook()
    }

    override func accessibilityValue() -> Any? { isChosen ? 1 : 0 }

    @objc private func choose() { handler() }

    private func updateLook() {
        cell?.setAccessibilityValue(isChosen ? 1 : 0)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = (isChosen ? HostStyle.faded(HostStyle.accent, 0.14) : HostStyle.Settings.fill).cgColor
        }
        label.style = HostTextStyle(size: 12, weight: isChosen ? .semibold : .medium)
        label.textColor = isChosen ? HostStyle.accent : .labelColor
    }

    private static func icon(bundleID: String) -> NSImage? {
        guard !bundleID.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
