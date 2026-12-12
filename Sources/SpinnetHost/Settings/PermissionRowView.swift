import AppKit
import SpinnetCore

struct PermissionTile {
    let icon: PhosphorIcon
}

extension PermissionTile {
    init(permission: PluginSystemPermission) {
        switch permission {
        case .accessibility: self.init(icon: .handPalm)
        case .screenRecording: self.init(icon: .scan)
        }
    }

}

class PermissionRowView: PrivacyLayoutView {
    private let tile: PermissionTileView
    private let titleLabel: HostLabel
    private let statusPill = PermissionStatusView()
    private let actionButton: PanelPillButton
    private let noteLabel = HostLabel(style: HostTextStyle(size: 11.5), color: .systemOrange)
    private let errorLabel = HostLabel(style: HostTextStyle(size: 11.5), color: .systemRed)
    private let restartButton = PermissionRestartLinkView()

    init(tile: PermissionTile, title: String, accessibilityName: String? = nil,
         action: @escaping () -> Void) {
        self.tile = PermissionTileView(tile)
        titleLabel = HostLabel(title, style: HostStyle.Settings.Font.body, color: HostStyle.Chrome.label)
        actionButton = PanelPillButton(title: "", prominent: false, action: action)
        super.init()
        spokenRole = .group
        setAccessibilityLabel(accessibilityName ?? title)
        errorLabel.isSelectable = true
        for view in [self.tile, titleLabel, statusPill, actionButton, noteLabel, errorLabel, restartButton] {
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

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s4
        let gap = HostStyle.Settings.Space.s2
        let badge = HostStyle.Settings.badgeSize
        let leading = inset + badge + HostStyle.Settings.Space.s3
        let action = actionButton.intrinsicContentSize
        let available = max(1, width - leading - inset)
        let textWidth = max(1, available - action.width - 2 * gap)
        let pill = statusPill.size(forWidth: max(textWidth / 2, textWidth - titleLabel.intrinsicContentSize.width))
        let title = titleLabel.size(forWidth: max(1, textWidth - pill.width))
        let height = max(HostStyle.Settings.Control.lg, title.height + 2 * gap, action.height)
        place(tile, x: inset, y: (height - badge) / 2, width: badge, height: badge, placing: placing)
        place(titleLabel, x: leading, y: (height - title.height) / 2,
              width: title.width, height: title.height, placing: placing)
        place(statusPill, x: width - inset - action.width - gap - pill.width, y: (height - pill.height) / 2,
              width: pill.width, height: pill.height, placing: placing)
        place(actionButton, x: width - inset - action.width, y: (height - action.height) / 2,
              width: action.width, height: action.height, placing: placing)

        var y = height
        for view in [noteLabel, errorLabel, restartButton] where !view.isHidden {
            let height = contentHeight(of: view, width: available)
            let width = view === restartButton ? view.intrinsicContentSize.width : available
            place(view, x: leading, y: y, width: width, height: height, placing: placing)
            y += height + gap
        }
        return y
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
    init(_ tile: PermissionTile) {
        icon = HostIconView(tile.icon, size: 12, color: HostStyle.accent)
        super.init()
        setAccessibilityElement(false)
        layer?.cornerRadius = HostStyle.Settings.badgeSize / 2
        addSubview(icon)
        refreshLayerColors()
    }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.faded(HostStyle.accent, HostStyle.Settings.badgeTint).cgColor
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        let side = icon.size
        icon.frame = NSRect(x: pixelRounded(bounds.midX - side / 2), y: pixelRounded(bounds.midY - side / 2),
                            width: side, height: side)
    }
}
