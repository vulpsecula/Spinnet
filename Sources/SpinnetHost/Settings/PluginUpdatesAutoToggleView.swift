import AppKit

/// The small native switch in the banner, with the same named action and
/// explanation as the SwiftUI switch's accessibility representation.
final class PluginUpdatesAutoToggleView: PluginLibraryLayout {
    private let toggle: GeneralSettingsToggle
    private let hint = localized("When on, Spinnet checks daily and applies accepted Plugin updates. Manual updates ask you to confirm.")

    init(updates: PluginUpdatesModel) {
        let label = localized("Update Plugins Automatically")
        toggle = GeneralSettingsToggle(label: label, hint: hint) { updates.checksAutomatically = $0 }
        super.init()
        toggle.controlSize = .small
        toggle.isOn = updates.checksAutomatically
        toggle.toolTip = hint
        addSubview(toggle)
        // SwiftUI has a switch wrapper plus the labelled native switch.
        configureAccessibility(role: .button, label: nil)
        setAccessibilitySubrole(.switch)
        setAccessibilityChildren([toggle])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize { toggle.intrinsicContentSize }
    override func placeContent() { toggle.frame = bounds }

    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame.insetBy(dx: -1, dy: -1) }
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { .switch }
    override func isAccessibilityEnabled() -> Bool { toggle.isEnabled }
    override func accessibilityValue() -> Any? { NSNumber(value: toggle.isOn ? 1 : 0) }

    override func accessibilityPerformPress() -> Bool {
        guard toggle.isEnabled else { return false }
        toggle.isOn.toggle()
        return toggle.sendAction(toggle.action, to: toggle.target)
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .subrole: return accessibilitySubrole()?.rawValue
        case .children: return [toggle]
        case .value: return accessibilityValue()
        case .enabled: return NSNumber(value: isAccessibilityEnabled())
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
