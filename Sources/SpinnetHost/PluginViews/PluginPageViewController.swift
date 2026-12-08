import AppKit

final class PluginPageViewController: NSViewController, HostingSizing {
    private let page: PluginPageView

    init(model: PluginPageModel, fill: PluginPanelFill) {
        page = PluginPageView(model: model, fill: fill)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        let surface = PluginPagePanelSurfaceView(page: page)
        surface.frame = NSRect(x: 0, y: 0, width: PluginViewPanelWindow.width, height: 160)
        view = surface
    }

    // The panel owns its frame. AppKit's content runs under its title bar.
    func stopSizingWindow() {}
}

/// The panel can resize freely because its page reports its own size
/// explicitly. No intrinsic sizing constraints reach the window.
private final class PluginPagePanelSurfaceView: HostView {
    private let glass = HostGlassContainer(glass: .panel, cornerRadius: 0)
    private let page: PluginPageView

    init(page: PluginPageView) {
        self.page = page
        super.init()
        addSubview(glass)
        glass.contentView.addSubview(page)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        glass.frame = bounds
        page.frame = bounds
    }
}
