import AppKit

final class PluginPageViewController: NSViewController, PluginPanelSizing {
    private let page: PluginPageView

    init(model: PluginPageModel, fill: PluginPanelFill) {
        page = PluginPageView(model: model, fill: fill)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        let surface = PluginPanelSurfaceView(content: page)
        surface.frame = NSRect(x: 0, y: 0, width: PluginViewPanelWindow.width, height: 160)
        view = surface
    }

    // The panel owns its frame. AppKit's content runs under its title bar.
    func stopSizingWindow() {}
}
