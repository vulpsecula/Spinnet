import AppKit

final class ClipboardHistoryContentView: HostView {
    private typealias Controls = ClipboardHistoryControls
    enum Body {
        case none
        case loading
        case message(String)
        /// Nothing to list, and nothing will come until collection is on.
        case off(String)
        case list
    }

    private let glass = HostGlassView(glass: .panel, cornerRadius: HostStyle.Radius.panel, veil: HostStyle.hostWindowLightVeil)
    let titleBar = ClipboardHistoryControls.titleBar(localized("Clipboard History"), close: {})
    let header = ClipboardHistoryHeaderView()
    let list = ClipboardHistoryListView()
    let footer = ClipboardHistoryFooterView()
    private let headerDivider = ClipboardHistoryControls.divider()
    private let bannerDivider = ClipboardHistoryControls.divider()
    private let footerDivider = ClipboardHistoryControls.divider()
    private let loading = ClipboardHistoryLoadingView()
    private let message = Controls.label(lines: nil)
    private let banner = ClipboardHistoryStatusLabel(symbol: "pause.circle")
    private let managementError = ClipboardHistoryStatusLabel(symbol: "exclamationmark.triangle", color: .systemRed)
    /// Beside the banner over a list, else under the message.
    private lazy var turnOn = ClipboardHistoryButton(localized("Turn On")) { [weak self] in self?.onTurnOn() }
    var onTurnOn: () -> Void = {}

    override init() {
        super.init()
        turnOn.accessibleName = localized("Turn On Clipboard History")
        addSubview(glass)
        message.alignment = .center
        for view in [titleBar, header, headerDivider, managementError, banner, turnOn,
                     bannerDivider, footerDivider, footer, loading, message] {
            addSubview(view)
        }
        update(body: .none, banner: nil, managementError: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: 560, height: 420) }

    func update(body: Body, banner: String?, managementError: String?) {
        self.banner.text = banner ?? ""
        self.banner.isHidden = banner == nil
        turnOn.isHidden = banner == nil
        bannerDivider.isHidden = banner == nil
        self.managementError.text = managementError ?? ""
        self.managementError.isHidden = managementError == nil
        loading.isHidden = true
        message.isHidden = true
        footer.isHidden = true
        footerDivider.isHidden = true
        switch body {
        case .none:
            list.removeFromSuperview()
        case .loading:
            list.removeFromSuperview()
            loading.isHidden = false
        case .message(let value):
            list.removeFromSuperview()
            message.text = value
            message.isHidden = false
        case .off(let value):
            list.removeFromSuperview()
            message.text = value
            message.isHidden = false
            turnOn.isHidden = false
        case .list:
            if list.superview == nil { addSubview(list, positioned: .below, relativeTo: footerDivider) }
            footer.isHidden = false
            footerDivider.isHidden = false
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        glass.frame = bounds
        let width = bounds.width
        let titleHeight = titleBar.intrinsicContentSize.height
        titleBar.frame = NSRect(x: 0, y: 0, width: width, height: titleHeight)
        header.frame = NSRect(x: 0, y: titleHeight, width: width, height: header.intrinsicContentSize.height)
        headerDivider.frame = NSRect(x: 0, y: header.frame.maxY, width: width, height: 0)
        var y = headerDivider.frame.maxY
        if !managementError.isHidden {
            let width = max(0, min(managementError.intrinsicContentSize.width, width - 32))
            let height = managementError.height(at: width)
            Controls.place(managementError, x: 16, centerY: y + 8 + height / 2,
                           size: NSSize(width: width, height: height))
            y += height + 16
        }
        if !banner.isHidden {
            let buttonSize = turnOn.intrinsicContentSize
            let buttonX = width - 16 - buttonSize.width
            let width = max(0, min(banner.intrinsicContentSize.width, buttonX - 24))
            let labelHeight = banner.height(at: width)
            let height = max(buttonSize.height, labelHeight) + 16
            let center = y + height / 2
            Controls.place(turnOn, x: buttonX, centerY: center, size: buttonSize)
            Controls.place(banner, x: 16, centerY: center, size: NSSize(width: width, height: labelHeight))
            bannerDivider.frame = NSRect(x: 0, y: y + height, width: bounds.width, height: 1)
            y += height + 1
        }

        let center = (y + bounds.height) / 2
        if !loading.isHidden {
            Controls.place(loading, x: (width - loading.intrinsicContentSize.width) / 2, centerY: center)
        }
        if !message.isHidden {
            let width = min(max(0, width - 32), message.intrinsicContentSize.width)
            let size = NSSize(width: width, height: message.size(forWidth: width).height)
            let button = turnOn.isHidden || !banner.isHidden ? .zero : turnOn.intrinsicContentSize
            let gap = button.height > 0 ? HostStyle.Settings.Space.s3 : 0
            let top = center - (size.height + gap + button.height) / 2
            Controls.place(message, x: (bounds.width - width) / 2, centerY: top + size.height / 2, size: size)
            if button.height > 0 {
                Controls.place(turnOn, x: (bounds.width - button.width) / 2,
                               centerY: top + size.height + gap + button.height / 2, size: button)
            }
        }
        if list.superview != nil {
            let height = footer.intrinsicContentSize.height
            footer.frame = NSRect(x: 0, y: bounds.height - height, width: width, height: height)
            footerDivider.frame = NSRect(x: 0, y: footer.frame.minY, width: width, height: 0)
            list.frame = NSRect(x: 0, y: y, width: width, height: max(0, footerDivider.frame.minY - y))
        }
    }
}

/// Presents a system symbol and a message as one readable label.
final class ClipboardHistoryStatusLabel: HostView {
    private let icon = ClipboardHistoryDecorativeImage()
    private let label: HostLabel
    private let textOffset: CGFloat
    /// The text's offset on this display's pixel grid: SwiftUI keeps a
    /// half-point offset at 2x and rounds it at 1x.
    private var textX: CGFloat { pixelRounded(textOffset) }

    var text: String {
        get { label.text }
        set {
            label.text = newValue
            setAccessibilityValue(newValue)
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }

    init(symbol: String, color: NSColor = .secondaryLabelColor) {
        label = ClipboardHistoryControls.label(style: ClipboardHistoryControls.callout, color: .secondaryLabelColor, lines: nil)
        textOffset = switch symbol {
        case "pause.circle": 21
        case "exclamationmark.triangle": 21.5
        default: 22
        }
        super.init()
        icon.image = ClipboardHistoryControls.symbol(symbol, size: 12)
        icon.contentTintColor = color
        label.accessibilityKind = .hidden
        addSubview(icon)
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        let size = label.intrinsicContentSize
        return NSSize(width: size.width + textX, height: size.height)
    }

    func height(at width: CGFloat) -> CGFloat {
        label.size(forWidth: width - textX).height
    }

    override func layout() {
        super.layout()
        let line = label.intrinsicContentSize.height
        let size = icon.image?.size ?? .zero
        if size.width > textOffset - 8 {
            // An icon wider than its slot keeps its size, as SwiftUI's Label
            // draws it, rather than shrinking to fit.
            icon.frame = NSRect(x: -1, y: pixelRounded((line - size.height) / 2), width: size.width, height: size.height)
        } else {
            icon.frame = NSRect(x: 0, y: 0, width: textOffset - 8, height: line)
        }
        let x = textX
        label.frame = NSRect(x: x, y: 0, width: max(0, bounds.width - x), height: bounds.height)
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.staticText.rawValue
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}

private final class ClipboardHistoryLoadingView: HostView {
    private let spinner = ClipboardHistoryControls.spinner(small: false)
    private let title = ClipboardHistoryControls.label(localized("Loading Clipboard History…"), color: .secondaryLabelColor)

    override init() {
        super.init()
        title.accessibilityKind = .hidden
        addSubview(spinner)
        addSubview(title)
        setAccessibilityElement(true)
        setAccessibilityRole(.busyIndicator)
        setAccessibilityLabel(title.text)
        setAccessibilityValue(0)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: max(32, title.intrinsicContentSize.width), height: 37 + title.intrinsicContentSize.height)
    }

    override func layout() {
        super.layout()
        spinner.frame = NSRect(x: (bounds.width - 32) / 2, y: 0, width: 32, height: 32)
        title.frame = NSRect(x: 0, y: 37, width: bounds.width, height: title.intrinsicContentSize.height)
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .role { return NSAccessibility.Role.busyIndicator.rawValue }
        return super.accessibilityAttributeValue(attribute)
    }
}
