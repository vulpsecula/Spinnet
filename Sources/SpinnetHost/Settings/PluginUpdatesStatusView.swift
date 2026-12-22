import AppKit

/// The update banner's icon, text and action form one VoiceOver element.
final class PluginUpdatesStatusView: PluginLibraryLayout {
    private let line: PluginLibraryLine
    private let tint: NSColor
    private let updateButton: NSButton?
    private let busy: Bool
    private let status: String
    private let icon: NSView

    init(tint: NSColor, icon: NSView, text: NSView, spoken: String, updateButton: NSButton?, busy: Bool) {
        self.tint = tint
        self.busy = busy
        self.icon = icon
        status = spoken
        self.updateButton = updateButton
        // A banner's leading icon keeps the banner's 8 gap (DESIGN.md, the grid).
        line = PluginLibraryLine([icon, text] + (updateButton.map { [$0] } ?? []), spacing: HostStyle.Settings.Space.s2, flexible: 1)
        line.insets = NSEdgeInsets(top: HostStyle.Settings.Space.s2, left: HostStyle.Settings.Space.s3,
                                   bottom: HostStyle.Settings.Space.s2, right: HostStyle.Settings.Space.s3)
        super.init()
        layer?.cornerRadius = 14
        layer?.cornerCurve = .continuous
        addSubview(line)
        if let updateButton {
            configureAccessibility(role: .button, label: "\(spoken), \(updateButton.title)")
            setAccessibilityCustomActions([NSAccessibilityCustomAction(name: updateButton.title) { [weak updateButton] in
                guard let updateButton, updateButton.isEnabled else { return false }
                updateButton.performClick(nil)
                return true
            }])
        } else if busy {
            configureAccessibility(role: .busyIndicator, label: spoken)
        } else {
            configureAccessibility(role: .staticText, label: nil)
        }
        setAccessibilityChildren(busy ? [icon] : [])
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func measure(width: CGFloat) -> NSSize { line.measure(width: width) }
    override func placeContent() { line.frame = bounds }
    override func updateLayerColors() { layer?.backgroundColor = tint.withAlphaComponent(0.08).cgColor }

    override func accessibilityValue() -> Any? {
        if busy { return NSNumber(value: 0) }
        return updateButton == nil ? status : nil
    }

    override func isAccessibilityEnabled() -> Bool { updateButton?.isEnabled ?? true }

    override func accessibilityPerformPress() -> Bool {
        guard let updateButton, updateButton.isEnabled else { return false }
        updateButton.performClick(nil)
        return true
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return busy ? [icon] : [] }
        if attribute == .value { return accessibilityValue() }
        if attribute == .enabled { return NSNumber(value: isAccessibilityEnabled()) }
        return super.accessibilityAttributeValue(attribute)
    }
}
