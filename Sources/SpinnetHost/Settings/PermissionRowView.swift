import AppKit
import SpinnetCore

struct PermissionTile {
    let icon: PhosphorIcon
    let top: UInt32
    let bottom: UInt32
}

extension PermissionTile {
    init(permission: PluginSystemPermission) {
        switch permission {
        case .accessibility: self.init(icon: .handPalm, top: 0x5AA3FF, bottom: 0x1A62E0)
        case .screenRecording: self.init(icon: .scan, top: 0xFF8F8F, bottom: 0xE5484D)
        }
    }

}

class PermissionRowView: PrivacyLayoutView {
    private let tile: PermissionTileView
    private let titleLabel: HostLabel
    private let detail: HostLabel
    private let statusPill = PermissionStatusView()
    private let actionButton: PanelPillButton
    private let noteLabel = HostLabel(style: HostTextStyle(size: 11.5), color: .systemOrange)
    private let errorLabel = HostLabel(style: HostTextStyle(size: 11.5), color: .systemRed)
    private let restartButton = PermissionRestartLinkView()

    init(tile: PermissionTile, title: String, detail: String, accessibilityName: String? = nil,
         action: @escaping () -> Void) {
        self.tile = PermissionTileView(tile)
        titleLabel = HostLabel(title, style: HostTextStyle(size: 13, weight: .semibold), color: HostStyle.Chrome.label)
        self.detail = HostLabel(detail, style: HostTextStyle(size: 12), color: HostStyle.Chrome.secondary)
        actionButton = PanelPillButton(title: "", prominent: false, action: action)
        super.init()
        spokenRole = .group
        setAccessibilityLabel(accessibilityName ?? title)
        errorLabel.isSelectable = true
        for view in [self.tile, titleLabel, statusPill, actionButton, self.detail, noteLabel, errorLabel, restartButton] {
            addSubview(view)
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(status: String, tone: SettingsStatusPill.Tone, note: String? = nil, error: String? = nil,
                actionTitle: String, actionDisabled: Bool = false, restart: (() -> Void)? = nil) {
        statusPill.update(status: status, tone: tone, title: titleLabel.text)
        if actionButton.title != actionTitle { actionButton.title = actionTitle }
        let actionLabel = actionTitle.replacingOccurrences(of: "…", with: "")
        actionButton.setAccessibilityLabel(actionLabel)
        actionButton.setAccessibilityTitle("")
        actionButton.cell?.setAccessibilityLabel(actionLabel)
        actionButton.cell?.setAccessibilityTitle("")
        actionButton.isEnabled = !actionDisabled
        noteLabel.text = note ?? ""
        noteLabel.isHidden = note == nil
        errorLabel.text = error ?? ""
        errorLabel.isHidden = error == nil
        restartButton.actionHandler = restart ?? {}
        restartButton.isHidden = restart == nil
        invalidatePrivacyLayout()
    }

    override func accessibilityFrame() -> NSRect {
        let content = bounds.insetBy(dx: 0, dy: 14)
        return window.map { $0.convertToScreen(convert(content, to: nil)) } ?? .zero
    }

    // The row's wrapped permission text follows the half-point divider.
    override var alignsLabelsToPixels: Bool { false }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let top: CGFloat = 14
        let leading: CGFloat = 42
        let available = max(1, width - leading)
        let action = actionButton.intrinsicContentSize
        let textWidth = max(1, available - action.width - 32)
        let naturalTitle = titleLabel.intrinsicContentSize
        // Give the title and pill an equal share when both are long. A
        // shorter title leaves the balance to the pill's one-line text.
        let pill = statusPill.size(forWidth: max(textWidth / 2, textWidth - naturalTitle.width))
        let title = titleLabel.size(forWidth: max(1, textWidth - pill.width))
        let headerHeight = max(30, title.height)
        place(tile, y: top, width: 30, height: 30, placing: placing)
        place(titleLabel, x: leading, y: top + (headerHeight - title.height) / 2,
              width: title.width, height: title.height, placing: placing)
        place(statusPill, x: leading + title.width + 8, y: top + (headerHeight - pill.height) / 2,
              width: pill.width, height: pill.height, placing: placing)
        place(actionButton, x: width - action.width, y: top + (headerHeight - action.height) / 2,
              width: action.width, height: action.height, placing: placing)

        var y = top + headerHeight
        for view in [detail, noteLabel, errorLabel, restartButton] where !view.isHidden {
            y += 4
            let height = contentHeight(of: view, width: available)
            let width = view === restartButton ? view.intrinsicContentSize.width : available
            place(view, x: leading, y: y, width: width, height: height, placing: placing)
            y += height
        }
        return y + 14
    }
}

private final class PermissionStatusView: PrivacyLayoutView {
    private let pill = SettingsStatusPill(text: "")

    override init() {
        super.init()
        spokenRole = .staticText
        setAccessibilityChildren([])
        pill.setAccessibilityElement(false)
        (pill.subviews.first as? HostLabel)?.accessibilityKind = .hidden
        addSubview(pill)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func size(forWidth width: CGFloat) -> NSSize {
        let natural = pill.intrinsicContentSize
        guard width < natural.width, let label = pill.subviews.first as? HostLabel else { return natural }
        return NSSize(width: label.size(forWidth: max(1, width - 16)).width + 16, height: natural.height)
    }

    override func accessibilityChildren() -> [Any]? { [] }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return [] }
        return super.accessibilityAttributeValue(attribute)
    }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    override func layout() {
        super.layout()
        pill.frame = bounds
    }

    func update(status: String, tone: SettingsStatusPill.Tone, title: String) {
        if pill.text != status { pill.text = status }
        pill.tone = tone
        setAccessibilityValue("\(title): \(status)")
    }
}

private final class PermissionRestartLinkView: HostView {
    private let button = RestartSpinnetLinkButton(action: {})
    private let label = HostLabel(localized("Restart Spinnet"), color: .linkColor)

    var actionHandler: () -> Void {
        get { button.actionHandler }
        set { button.actionHandler = newValue }
    }

    override init() {
        super.init()
        setAccessibilityElement(false)
        label.accessibilityKind = .hidden
        label.quantizesGlyphs = false
        // On this page SwiftUI's link inherits the stage font. Keep the
        // link's interaction and draw the title in the page's text style.
        button.title = ""
        addSubview(label)
        addSubview(button)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { label.intrinsicContentSize }

    override func layout() {
        super.layout()
        label.frame = bounds
        button.frame = bounds
    }
}

private final class PermissionTileView: HostView {
    private let icon: HostIconView
    private let gradient = CAGradientLayer()

    init(_ tile: PermissionTile) {
        icon = HostIconView(tile.icon, size: 17, color: .white)
        super.init()
        setAccessibilityElement(false)
        addSubview(icon)
        gradient.colors = [HostStyle.rgb(tile.top).cgColor, HostStyle.rgb(tile.bottom).cgColor]
        gradient.startPoint = CGPoint(x: 0.33, y: 0)
        gradient.endPoint = CGPoint(x: 0.67, y: 1)
        gradient.cornerRadius = 8
        gradient.cornerCurve = .continuous
        layer?.addSublayer(gradient)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        withoutLayerActions { gradient.frame = bounds }
        let side = icon.size
        icon.frame = NSRect(x: pixelRounded(bounds.midX - side / 2), y: pixelRounded(bounds.midY - side / 2),
                            width: side, height: side)
    }
}
