import AppKit

/// A Plugin View's pop-up, as Settings draws one: 28 high on glass, the
/// chosen title 12 in, then the Host's up-down caret 8 from the end. The
/// menu, its keys and its accessibility are NSPopUpButton's.
class PluginPopUpButton: NSPopUpButton, HostEnvironmentReading {
    private let glass = HostControlGlass()
    let shownTitle = HostLabel(color: HostStyle.Chrome.label)
    private let caret = HostIconView(.chevronsUpDown, size: 12, color: HostStyle.Chrome.secondary)
    private static let leading = HostStyle.Settings.Space.s3
    private static let trailing = HostStyle.Settings.Space.s2
    private var widest: (titles: [String], scale: CGFloat, width: CGFloat)?

    init(popUpCell: NSPopUpButtonCell? = nil) {
        super.init(frame: .zero, pullsDown: false)
        if let popUpCell { cell = popUpCell }
        isBordered = false
        wantsLayer = true
        shownTitle.lineLimit = 1
        shownTitle.accessibilityKind = .hidden
        caret.setAccessibilityElement(false)
        for view in [glass, shownTitle, caret] as [NSView] { addSubview(view) }
        hostEnvironmentDidChange()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var isFlipped: Bool { true }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
    override var isEnabled: Bool { didSet { updateColors() } }

    /// As wide as its widest choice, so it keeps its width when one is chosen.
    override var intrinsicContentSize: NSSize {
        let titles = itemTitles, scale = hostEnvironment.textScale
        if widest?.titles != titles || widest?.scale != scale {
            let font = shownTitle.style.nsFont(scale: scale)
            let width = titles.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
            widest = (titles, scale, ceil(width))
        }
        return NSSize(width: Self.leading + (widest?.width ?? 0) + 8 + caret.size + Self.trailing,
                      height: HostStyle.Settings.Control.sm)
    }

    override func layout() {
        super.layout()
        glass.frame = bounds
        showSelection()
    }

    // The selection changes through several of NSPopUpButton's own methods,
    // and from its menu; each marks the button for display.
    override func viewWillDraw() {
        showSelection()
        super.viewWillDraw()
    }

    override func draw(_ dirtyRect: NSRect) {}

    private func showSelection() {
        let title = titleOfSelectedItem ?? ""
        if shownTitle.text != title { shownTitle.text = title }
        let size = shownTitle.intrinsicContentSize
        let caretX = bounds.width - Self.trailing - caret.size
        shownTitle.frame = NSRect(x: Self.leading, y: pixelRounded((bounds.height - size.height) / 2),
                                  width: min(size.width, max(0, caretX - 8 - Self.leading)), height: size.height)
        caret.frame = NSRect(x: caretX, y: (bounds.height - caret.size) / 2, width: caret.size, height: caret.size)
    }

    private func updateColors() {
        let opacity = isEnabled ? 1.0 : 0.5
        shownTitle.textColor = HostStyle.faded(HostStyle.Chrome.label, opacity)
        caret.color = HostStyle.faded(HostStyle.Chrome.secondary, opacity)
        glass.alphaValue = opacity
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: glass.cornerRadius, yRadius: glass.cornerRadius).fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { hostEnvironmentDidChange() }
    }

    func hostEnvironmentDidChange() {
        font = shownTitle.style.nsFont(scale: hostEnvironment.textScale)
        shownTitle.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }
}
