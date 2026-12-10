import AppKit

/// SwiftUI's indeterminate progress control exposes the progress element
/// around the spinning AppKit indicator. A combined banner supplies the
/// outer element itself.
final class PluginLibraryProgressIndicator: PluginLibraryLayout {
    private let indicator = NSProgressIndicator()
    private let exposesProgress: Bool

    init(label: String? = nil, exposesProgress: Bool = true) {
        self.exposesProgress = exposesProgress
        super.init()
        indicator.controlSize = .small
        indicator.style = .spinning
        indicator.isIndeterminate = true
        indicator.startAnimation(nil)
        addSubview(indicator)
        if exposesProgress {
            configureAccessibility(role: .busyIndicator, label: label)
            setAccessibilityChildren([indicator])
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize { NSSize(width: 16, height: 16) }
    override func placeContent() { indicator.frame = bounds }

    override func accessibilityValue() -> Any? { exposesProgress ? NSNumber(value: 0) : nil }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .value { return accessibilityValue() }
        if attribute == .children { return [indicator] }
        return super.accessibilityAttributeValue(attribute)
    }
}
