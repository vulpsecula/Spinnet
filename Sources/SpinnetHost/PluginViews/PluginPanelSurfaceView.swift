import AppKit

/// The panel can resize freely because its content reports its own size
/// explicitly. No intrinsic sizing constraints reach the window.
final class PluginPanelSurfaceView: HostView {
    private let glass = HostGlassContainer(glass: .panel, cornerRadius: 0)
    private let content: NSView

    init(content: NSView) {
        self.content = content
        super.init()
        addSubview(glass)
        glass.contentView.addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        glass.frame = bounds
        content.frame = bounds
    }
}
