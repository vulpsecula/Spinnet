import AppKit

final class PluginViewDetailHairlineView: HostView {
    override init() {
        super.init()
        setAccessibilityElement(false)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.faded(.labelColor, 0.1).cgColor
    }
}
