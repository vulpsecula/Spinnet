import AppKit
import SpinnetCore

/// The Welcome Guide's System Permissions step: the explanation and the card of
/// Accessibility and Screen Recording rows.
final class WelcomeGuidePermissionsView: HostView {
    private let explanation = HostLabel(
        localized("Accessibility lets Spinnet see the mouse trigger and work with selected text. Screen Recording is needed only for screenshots."),
        color: .secondaryLabelColor
    )
    private let card = SettingsCardView()
    private let rows: [WelcomeGuidePermissionRowView]
    private let dividers: [WelcomeGuideDivider]

    init(privacy: PrivacyPermissionsModel, openURL: @escaping (URL) -> Bool) {
        let permissions = PluginSystemPermission.allCases
        rows = permissions.map { WelcomeGuidePermissionRowView(permission: $0, privacy: privacy, openURL: openURL) }
        dividers = Array(permissions.dropFirst()).map { _ in WelcomeGuideDivider() }
        super.init()
        setAccessibilityElement(false)
        addSubview(explanation)
        addSubview(card)
        for (index, row) in rows.enumerated() {
            card.contentView.addSubview(row)
            if index < dividers.count { card.contentView.addSubview(dividers[index]) }
        }
        updatePermissions()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updatePermissions() {
        for row in rows {
            if row.update() { needsLayout = true }
        }
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let width = max(1, bounds.width)
        let explanationSize = explanation.size(forWidth: width)
        explanation.frame = NSRect(origin: .zero, size: explanationSize)

        let rowWidth = max(1, width - 28)
        var y: CGFloat = 0
        for (index, row) in rows.enumerated() {
            let rowHeight = row.size(forWidth: rowWidth).height
            row.frame = NSRect(x: 14, y: y, width: rowWidth, height: rowHeight)
            y += rowHeight
            if index < dividers.count {
                let dividerHeight = dividers[index].intrinsicContentSize.height
                dividers[index].frame = NSRect(x: 14, y: y, width: rowWidth, height: dividerHeight)
                y += dividerHeight
            }
        }
        card.frame = NSRect(x: 0, y: explanationSize.height + 16, width: width, height: y)
    }

    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: [explanation] + rows)
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return accessibilityChildren() }
        return super.accessibilityAttributeValue(attribute)
    }
}

private final class WelcomeGuidePermissionRowView: HostView {
    private let permission: PluginSystemPermission
    private let privacy: PrivacyPermissionsModel
    private let icon = WelcomeGuideSymbolView()
    private let titleLabel: HostLabel
    private let explanationLabel: HostLabel
    private let statusLabel = WelcomeGuideAccessibleLabel()
    private let actionButton: PluginSheetButton
    private let restartLink: WelcomeGuideRestartLinkView
    private var state: State?

    private static let statusFont = NSFont.systemFont(ofSize: 10, weight: .medium)

    private struct State: Equatable {
        let granted: Bool
        let status: String
        let actionTitle: String?
        let offersRestart: Bool
    }

    init(permission: PluginSystemPermission, privacy: PrivacyPermissionsModel, openURL: @escaping (URL) -> Bool) {
        self.permission = permission
        self.privacy = privacy
        titleLabel = pluginSheetLabel(permission.localizedTitle, .headline)
        explanationLabel = pluginSheetLabel(permission.localizedExplanation, .caption, color: .secondaryLabelColor)
        actionButton = PluginSheetButton("", size: .small) {
            privacy.performAction(for: permission, openURL: openURL)
        }
        restartLink = WelcomeGuideRestartLinkView(action: privacy.restart)
        super.init()
        setAccessibilityElement(false)
        statusLabel.textColor = .secondaryLabelColor
        for child: NSView in [icon, titleLabel, explanationLabel, statusLabel, actionButton, restartLink] {
            addSubview(child)
        }
        update()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    @discardableResult
    func update() -> Bool {
        let granted = privacy.isGranted(permission)
        let status = privacy.statusTitle(for: permission)
        let title = granted ? nil : privacy.actionTitle(for: permission)
        let restart = !granted && privacy.offersRestart(for: permission)
        let next = State(granted: granted, status: status, actionTitle: title, offersRestart: restart)
        guard state != next else { return false }
        state = next

        icon.configure(symbol: granted ? "checkmark.circle.fill" : "exclamationmark.circle",
                       color: granted ? .systemGreen : .systemOrange,
                       exposesAccessibility: true)
        statusLabel.attributedText = NSAttributedString(string: status, attributes: [.font: Self.statusFont])
        statusLabel.spokenLabel = "\(permission.localizedTitle): \(status)"

        actionButton.isHidden = title == nil
        if let title {
            actionButton.title = title
            actionButton.nameForAccessibility(title.replacingOccurrences(of: "…", with: ""))
        }
        restartLink.isHidden = !restart
        needsLayout = true
        return true
    }

    func size(forWidth width: CGFloat) -> NSSize {
        measure(width: width, place: false)
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        _ = measure(width: bounds.width, place: true)
    }

    private func measure(width: CGFloat, place: Bool) -> NSSize {
        let iconColumn: CGFloat = 22
        let spacing: CGFloat = 12
        let textX = iconColumn + spacing

        let actionSize = actionButton.isHidden ? .zero : actionButton.intrinsicContentSize
        let restartSize = restartLink.isHidden ? .zero : restartLink.intrinsicContentSize
        let trailingWidth = max(actionSize.width, restartSize.width)
        let trailingHeight = actionButton.isHidden ? 0 : actionSize.height + (restartLink.isHidden ? 0 : 4 + restartSize.height)
        let reservedTrailing = actionButton.isHidden ? 24 : (trailingWidth + 36)
        let textWidth = max(1, width - textX - reservedTrailing)

        let titleSize = titleLabel.size(forWidth: textWidth)
        let explanationSize = explanationLabel.size(forWidth: textWidth)
        let statusSize = statusLabel.size(forWidth: textWidth)
        let textHeight = titleSize.height + 3 + explanationSize.height + 3 + statusSize.height

        let iconSize = icon.intrinsicContentSize
        let contentHeight = max(iconSize.height, max(textHeight, trailingHeight))
        let totalHeight = contentHeight + 24

        if place {
            let iconY = 12 + pixelRounded((contentHeight - iconSize.height) / 2, .toNearestOrEven)
            let iconX = pixelRounded((iconColumn - iconSize.width) / 2, .toNearestOrEven)
            icon.frame = NSRect(x: iconX, y: iconY, width: iconSize.width, height: iconSize.height)

            var textY = 12 + pixelRounded((contentHeight - textHeight) / 2, .toNearestOrEven)
            titleLabel.frame = NSRect(x: textX, y: textY, width: titleSize.width, height: titleSize.height)
            textY += titleSize.height + 3
            explanationLabel.frame = NSRect(x: textX, y: textY, width: explanationSize.width, height: explanationSize.height)
            textY += explanationSize.height + 3
            statusLabel.frame = NSRect(x: textX, y: textY, width: statusSize.width, height: statusSize.height)

            if !actionButton.isHidden {
                var trailingY = 12 + pixelRounded((contentHeight - trailingHeight) / 2, .toNearestOrEven)
                actionButton.frame = NSRect(x: width - actionSize.width, y: trailingY,
                                            width: actionSize.width, height: actionSize.height)
                if !restartLink.isHidden {
                    trailingY += actionSize.height + 4
                    restartLink.frame = NSRect(x: width - restartSize.width, y: trailingY,
                                               width: restartSize.width, height: restartSize.height)
                }
            }
        }
        return NSSize(width: width, height: totalHeight)
    }

    override func accessibilityChildren() -> [Any]? {
        let trailing: [NSView] = [actionButton, restartLink].filter { !$0.isHidden }
        return NSAccessibility.unignoredChildren(from: [icon, titleLabel, explanationLabel, statusLabel] + trailing)
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return accessibilityChildren() }
        return super.accessibilityAttributeValue(attribute)
    }
}

/// An SF Symbol sized to a fixed font or to the Host's body text scale.
final class WelcomeGuideSymbolView: NSImageView, HostEnvironmentReading {
    private var symbolName = ""
    private var fixedFont: NSFont?
    private var fixedWeight: NSFont.Weight = .regular
    private var exposesAccessibility = false
    private var spokenName: String?
    /// The height SwiftUI lays this symbol out at, where it is known to differ
    /// from the image's: `NSImage.size` rounds a symbol's exact height up to a
    /// whole point, while SwiftUI keeps the exact height and rounds it to the
    /// pixel grid (17.5 pt for `circle.grid.cross` at `.headline` on a 2x
    /// screen, 18 pt at 1x).
    var layoutHeight: CGFloat? {
        didSet { if layoutHeight != oldValue { invalidateIntrinsicContentSize() } }
    }

    init() {
        super.init(frame: .zero)
        imageScaling = .scaleNone
        setAccessibilityElement(false)
        cell?.setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func configure(symbol: String, color: NSColor, font: NSFont? = nil, weight: NSFont.Weight = .regular,
                   exposesAccessibility: Bool = false) {
        let changed = symbolName != symbol || fixedFont != font || fixedWeight != weight
        symbolName = symbol
        fixedFont = font
        fixedWeight = weight
        self.exposesAccessibility = exposesAccessibility
        contentTintColor = color
        setAccessibilityElement(exposesAccessibility)
        cell?.setAccessibilityElement(false)
        if changed || image == nil { refreshImage() }
    }

    private var activeFont: NSFont {
        fixedFont ?? HostStyle.TextStyle.body.nsFont(scale: hostEnvironment.textScale)
    }

    override var intrinsicContentSize: NSSize {
        guard let image else { return .zero }
        let height = layoutHeight.map { pixelRounded($0, .up) } ?? pixelRounded(image.size.height)
        return NSSize(width: pixelRounded(image.alignmentRect.width), height: height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshImage()
    }

    func hostEnvironmentDidChange() {
        guard fixedFont == nil else { return }
        refreshImage()
    }

    override func isAccessibilityElement() -> Bool { exposesAccessibility }
    override func accessibilityRole() -> NSAccessibility.Role? { exposesAccessibility ? .image : nil }
    override func accessibilityLabel() -> String? { exposesAccessibility ? spokenName : nil }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityChildren() -> [Any]? { [] }

    override func accessibilityFrame() -> NSRect {
        guard exposesAccessibility else { return .zero }
        let side = pixelRounded(activeFont.pointSize)
        let x = pixelRounded((bounds.width - side) / 2, .toNearestOrEven)
        let y = pixelRounded((bounds.height - side) / 2, .toNearestOrEven)
        let rect = NSRect(x: x, y: y, width: side, height: side)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        guard exposesAccessibility else {
            return attribute == .children ? [] : nil
        }
        switch attribute {
        case .role: return NSAccessibility.Role.image.rawValue
        case .description: return spokenName
        case .title, .value: return nil
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    private func refreshImage() {
        guard !symbolName.isEmpty else { image = nil; spokenName = nil; return }
        let font = activeFont
        let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: font.pointSize, weight: fixedWeight))
        image = symbol
        if let raw = symbol?.accessibilityDescription, !raw.isEmpty {
            spokenName = raw.prefix(1).localizedUppercase + raw.dropFirst()
        } else {
            spokenName = nil
        }
        invalidateIntrinsicContentSize()
    }
}

/// RestartSpinnetLink inherits the sheet's body hostFont in SwiftUI; keep
/// RestartSpinnetLinkButton's link interaction and accessibility while drawing
/// the title in the Host's body text style.
private final class WelcomeGuideRestartLinkView: HostView {
    private let button: RestartSpinnetLinkButton
    private let label: HostLabel

    init(action: @escaping () -> Void) {
        button = RestartSpinnetLinkButton(action: action)
        label = HostLabel(button.title, color: .linkColor)
        super.init()
        setAccessibilityElement(false)
        label.accessibilityKind = .hidden
        label.quantizesGlyphs = false
        button.title = ""
        addSubview(label)
        addSubview(button)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { label.intrinsicContentSize }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        label.frame = bounds
        button.frame = bounds
    }
}

/// A static-text label whose VoiceOver value differs from its visible string.
final class WelcomeGuideAccessibleLabel: HostView {
    private let label = HostLabel()
    var spokenLabel: String? {
        didSet { updateAccessibility() }
    }
    var textColor: NSColor {
        get { label.textColor }
        set { label.textColor = newValue }
    }
    var attributedText: NSAttributedString? {
        get { label.attributedText }
        set { label.attributedText = newValue; updateAccessibility() }
    }

    override init() {
        super.init()
        label.accessibilityKind = .hidden
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityChildren([])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func size(forWidth width: CGFloat) -> NSSize { label.size(forWidth: width) }

    override func layout() {
        super.layout()
        label.frame = bounds
    }

    private func updateAccessibility() {
        setAccessibilityLabel(nil)
        setAccessibilityValue(spokenLabel ?? (attributedText?.string ?? label.text))
    }

    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
    override func accessibilityChildren() -> [Any]? { [] }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.staticText.rawValue
        case .description: return nil
        case .value: return spokenLabel ?? (attributedText?.string ?? label.text)
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
