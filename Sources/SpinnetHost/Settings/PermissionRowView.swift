import AppKit
import SpinnetCore

struct PermissionTile {
    let icon: LucideIcon
}

extension PermissionTile {
    init(permission: PluginSystemPermission) {
        switch permission {
        case .accessibility: self.init(icon: .hand)
        case .screenRecording: self.init(icon: .scan)
        }
    }

}

/// The buttons of the rows in one card, which share one column 128 wide
/// (wider only if a title needs it) so they line up.
@MainActor
final class PermissionActionColumn {
    static let minimumWidth: CGFloat = 128
    private var rows: [WeakPermissionRow] = []

    func add(_ row: PermissionRowView) { rows.append(WeakPermissionRow(row: row)) }

    var width: CGFloat? { max(Self.minimumWidth, rows.compactMap { $0.row?.naturalActionWidth }.max() ?? 0) }

    func invalidate(except row: PermissionRowView) {
        for other in rows.compactMap(\.row) where other !== row { other.invalidatePrivacyLayout() }
    }

    private struct WeakPermissionRow { weak var row: PermissionRowView? }
}

/// A system permission: its name with its status under it, and its button,
/// as wide as the other buttons in the card, at the trailing edge.
class PermissionRowView: PrivacyLayoutView {
    private let tile: SettingsGlyphBadgeView
    private let titleLabel: HostLabel
    private let statusPill = PermissionStatusView()
    private let actionButton: PanelPillButton
    /// The card's button column; nil keeps the button its own width.
    var actionColumn: PermissionActionColumn? {
        didSet { actionColumn?.add(self) }
    }
    private let noteLabel = HostLabel(style: HostStyle.Settings.Font.bodySm, color: .systemOrange)
    private let errorLabel = HostLabel(style: HostStyle.Settings.Font.bodySm, color: .systemRed)
    private let restartButton = PermissionRestartLinkView()

    init(tile: PermissionTile, title: String, accessibilityName: String? = nil,
         action: @escaping () -> Void) {
        self.tile = SettingsGlyphBadgeView(tile.icon)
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

    /// `actionTitle` is the full title VoiceOver hears; the button shows only
    /// the action, `buttonTitle`, accent-filled when `prominent`.
    func update(status: String, tone: SettingsStatusPill.Tone, note: String? = nil, error: String? = nil,
                actionTitle: String, buttonTitle: String? = nil, prominent: Bool = false,
                actionDisabled: Bool = false, restart: (() -> Void)? = nil) {
        statusPill.update(status: status, tone: tone, title: titleLabel.text)
        let shown = buttonTitle ?? actionTitle
        if actionButton.title != shown { actionButton.title = shown }
        actionButton.prominent = prominent
        actionButton.setAccessibilityLabel(actionTitle)
        actionButton.setAccessibilityTitle("")
        actionButton.cell?.setAccessibilityLabel(actionTitle)
        actionButton.cell?.setAccessibilityTitle("")
        actionButton.isEnabled = !actionDisabled
        actionColumn?.invalidate(except: self)
        noteLabel.text = note ?? ""
        noteLabel.isHidden = note == nil
        errorLabel.text = error ?? ""
        errorLabel.isHidden = error == nil
        restartButton.actionHandler = restart ?? {}
        restartButton.isHidden = restart == nil
        invalidatePrivacyLayout()
    }

    /// Orange is for what cannot work: a permission nothing needs is quiet,
    /// one that is needed says what for.
    func update(_ permission: PluginSystemPermission, in privacy: PrivacyPermissionsModel, prominent: Bool = true) {
        let granted = privacy.isGranted(permission), need = privacy.need(for: permission)
        let status = privacy.statusTitle(for: permission)
        update(status: granted ? localized("Granted") : need ?? localized("Not needed"),
               tone: granted ? .good : need == nil ? .neutral : .attention,
               note: !granted && status != localized("\(permission.localizedTitle) required") ? status : nil,
               actionTitle: privacy.actionTitle(for: permission),
               buttonTitle: granted ? localized("Open Settings") : localized("Enable"),
               prominent: prominent && !granted && need != nil,
               restart: privacy.offersRestart(for: permission) ? privacy.restart : nil)
    }

    var naturalActionWidth: CGFloat { actionButton.intrinsicContentSize.width }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s4
        let gap = HostStyle.Settings.Space.s2
        let badge = HostStyle.Settings.badgeSize
        let leading = inset + badge + HostStyle.Settings.Space.s3
        let action = NSSize(width: max(naturalActionWidth, actionColumn?.width ?? 0),
                            height: actionButton.intrinsicContentSize.height)
        let available = max(1, width - leading - inset)
        let textWidth = max(1, available - action.width - 2 * gap)
        let title = titleLabel.size(forWidth: textWidth)
        let status = statusPill.size(forWidth: textWidth)
        let text = title.height + Self.statusGap + status.height
        let height = max(HostStyle.Settings.Control.lg, text + 2 * gap, action.height)
        let top = (height - text) / 2
        place(tile, x: inset, y: (height - badge) / 2, width: badge, height: badge, placing: placing)
        place(titleLabel, x: leading, y: top, width: title.width, height: title.height, placing: placing)
        place(statusPill, x: leading, y: top + title.height + Self.statusGap,
              width: status.width, height: status.height, placing: placing)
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

    private static let statusGap = HostStyle.Settings.subtitleGap
}

/// The status under a permission's name: the status pill's semantic dot
/// and its words in the secondary small body, as a Capability shows its
/// status, without the pill's fill. A neutral one has no dot.
private final class PermissionStatusView: PrivacyLayoutView {
    private let label = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private let dot = CALayer()
    private var tone = SettingsStatusPill.Tone.neutral
    private static let dotSize: CGFloat = 6
    private static let gap = HostStyle.Settings.glyphGap

    override init() {
        super.init()
        spokenRole = .staticText
        setAccessibilityChildren([])
        label.accessibilityKind = .hidden
        dot.cornerRadius = Self.dotSize / 2
        layer?.masksToBounds = false
        layer?.addSublayer(dot)
        addSubview(label)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var labelLeading: CGFloat { tone == .neutral ? 0 : Self.dotSize + Self.gap }

    func size(forWidth width: CGFloat) -> NSSize {
        let text = label.size(forWidth: max(1, width - labelLeading))
        return NSSize(width: labelLeading + text.width, height: text.height)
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
        let x = labelLeading
        label.frame = NSRect(x: x, y: 0, width: max(0, bounds.width - x), height: bounds.height)
        let lineHeight = label.size(forWidth: .infinity).height
        withoutLayerActions {
            dot.frame = NSRect(x: 0, y: pixelRounded((lineHeight - Self.dotSize) / 2),
                               width: Self.dotSize, height: Self.dotSize)
        }
    }

    override func updateLayerColors() {
        let tint: NSColor = switch tone {
        case .neutral: HostStyle.Chrome.tertiary
        case .good: .systemGreen
        case .attention: .systemOrange
        case .failed: .systemRed
        case .ongoing: .controlAccentColor
        }
        withoutLayerActions {
            dot.isHidden = tone == .neutral
            dot.backgroundColor = tint.cgColor
            dot.shadowColor = tint.cgColor
            dot.shadowOffset = .zero
            dot.shadowRadius = 3
            dot.shadowOpacity = 0.65
        }
    }

    func update(status: String, tone: SettingsStatusPill.Tone, title: String) {
        if label.text != status { label.text = status }
        self.tone = tone
        refreshLayerColors()
        setAccessibilityValue("\(title): \(status)")
        needsLayout = true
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
