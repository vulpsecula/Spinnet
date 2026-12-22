import AppKit

/// Close at the left, the title centred with an optional subtitle
/// beneath, and Pin at the right. Close stays out of the key view loop.
final class HostTitleBar: HostView {
    struct Pin: Equatable {
        var isPinned: Bool
        var label: String
        var help: String
    }

    var title: String { didSet { heading.text = title; invalidateSize() } }
    var subtitle: String? {
        didSet {
            detail.text = subtitle ?? ""
            detail.isHidden = !hasSubtitle
            invalidateSize()
        }
    }
    /// Nil removes the Pin button.
    var pin: Pin? { didSet { updatePin() } }
    var onClose: () -> Void = {}
    var onTogglePin: () -> Void = {}

    private let heading: HostLabel
    private let detail = HostLabel(style: HostStyle.TextStyle.secondary, color: .secondaryLabelColor)
    private let closeButton: HostCircleButton
    private var pinButton: HostCircleButton?

    init(title: String, closeLabel: String, closeHelp: String? = nil) {
        self.title = title
        heading = HostLabel(title, style: HostStyle.TextStyle.windowTitle)
        closeButton = HostCircleButton(icon: .x, label: closeLabel, help: closeHelp, action: {})
        super.init()
        closeButton.refusesFirstResponder = true
        closeButton.actionHandler = { [weak self] in self?.onClose() }
        heading.accessibilityKind = .heading
        heading.lineLimit = 1
        heading.truncationMode = .middle
        heading.alignment = .center
        detail.lineLimit = 1
        detail.alignment = .center
        detail.isHidden = true

        addSubview(closeButton)
        addSubview(heading)
        addSubview(detail)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        let controls = 2 * HostStyle.titleBarInset + HostStyle.titleBarButton * (pin == nil ? 1 : 2)
        let titleWidth = heading.intrinsicContentSize.width + 2 * headingInset
        let subtitleWidth = hasSubtitle ? detail.intrinsicContentSize.width + 2 * HostStyle.Space.l : 0
        return NSSize(width: max(controls, titleWidth, subtitleWidth),
                      height: HostStyle.titleBarHeight + (hasSubtitle ? HostStyle.panelSubtitleHeight : 0))
    }

    override func hostEnvironmentDidChange() {
        heading.hostEnvironmentDidChange()
        detail.hostEnvironmentDidChange()
        invalidateSize()
    }

    override func layout() {
        super.layout()
        let buttonSize = HostStyle.titleBarButton
        let buttonY = (HostStyle.titleBarHeight - buttonSize) / 2
        closeButton.frame = NSRect(x: HostStyle.titleBarInset, y: buttonY, width: buttonSize, height: buttonSize)
        pinButton?.frame = NSRect(x: bounds.width - HostStyle.titleBarInset - buttonSize,
                                  y: buttonY, width: buttonSize, height: buttonSize)
        let titleHeight = heading.intrinsicContentSize.height
        place(heading, inset: headingInset, y: (HostStyle.titleBarHeight - titleHeight) / 2)
                if hasSubtitle {
            let offset = (HostStyle.panelSubtitleHeight - detail.intrinsicContentSize.height) / 2
            place(detail, inset: HostStyle.Space.l, y: HostStyle.titleBarHeight + offset)
        }
    }

    override func accessibilityChildren() -> [Any]? {
        var elements: [NSView] = [closeButton, heading]
        if let pinButton { elements.append(pinButton) }
        if hasSubtitle { elements.append(detail) }
        return elements
    }

    private var hasSubtitle: Bool { subtitle?.isEmpty == false }
    private var headingInset: CGFloat { HostStyle.titleBarInset + HostStyle.titleBarButton + HostStyle.Space.s }

    private func place(_ label: HostLabel, inset: CGFloat, y: CGFloat) {
        let size = label.intrinsicContentSize
        label.frame = NSRect(x: inset, y: y, width: max(0, bounds.width - 2 * inset), height: size.height)
    }

    private func updatePin() {
        guard let pin else {
            pinButton?.removeFromSuperview()
            pinButton = nil
            invalidateSize()
            return
        }
        let icon = pin.isPinned ? PhosphorIcon.pushPin.weight(.fill) : PhosphorIcon.pushPin
        if let pinButton {
            pinButton.icon = icon
            pinButton.label = pin.label
            pinButton.help = pin.help
            pinButton.isOn = pin.isPinned
        } else {
            let button = HostCircleButton(icon: icon, label: pin.label, help: pin.help) { [weak self] in self?.onTogglePin() }
            button.isOn = pin.isPinned
            addSubview(button)
            pinButton = button
        }
        invalidateSize()
    }

    private func invalidateSize() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }
}
