import AppKit

final class PluginViewViewController: NSViewController, PluginPanelSizing {
    private let content: PluginViewComponentView

    init(model: PluginViewModel, fill: PluginPanelFill) {
        content = PluginViewComponentView(model: model, fill: fill)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        let surface = PluginPanelSurfaceView(content: content)
        surface.frame = NSRect(x: 0, y: 0, width: PluginViewPanelWindow.width, height: 160)
        view = surface
    }

    func stopSizingWindow() {}
}
