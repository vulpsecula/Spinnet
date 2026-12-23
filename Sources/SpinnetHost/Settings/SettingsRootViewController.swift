import AppKit
import Combine

/// The Settings window's content (#143): a native sidebar split view with
/// Settings Navigation beside the page (its 52-point header with the page
/// title on form pages, and a full-height stage on the Menu and Appearance pages), and
/// the Open Menu panel above both. Presents the window's sheets and alerts
/// from the models' state.
final class SettingsRootViewController: HostViewController {
    private let model: SettingsWindowModel
    private let openURL: (URL) -> Bool
    private lazy var presentations = SettingsPresentations(model: model, openURL: openURL,
                                                          openAccessibilitySettings: { [weak self] in
        self?.openAccessibilitySettings()
    })
    private lazy var navigation = SettingsNavigationView(statusBar: SettingsTriggerStatusBarView(
        trigger: model.trigger, privacy: model.privacy, onToggle: { [weak self] in
            guard let self else { return }
            setPanelOpen(!model.isOpenMenuPanelOpen, motion: .openClose)
        }
    ), onSelect: { [weak self] in self?.select($0) })
    private let pageTitle = HostLabel(style: HostStyle.Settings.Font.pageTitle, color: HostStyle.Chrome.label)
    private let split = NSSplitViewController()
    private let detail = HostView()
    private let stage = NSView()
    private let wallpaper = SettingsStageView()
    private var pageView: NSView?
    private var displayedPage: SettingsPage?
    private var panelLayer: SettingsOpenMenuPanelLayer?
    private lazy var permissionBanner = PermissionGuideBannerView(openSettings: { [weak self] in
        self?.openAccessibilitySettings()
    }, dismiss: { [weak self] in self?.model.privacy.dismissPermissionGuide() })
    private var panelMotion: HostMotion?
    private var hasAppeared = false
    private var presentationUpdateScheduled = false
    private var textScale: AnyCancellable?

    init(model: SettingsWindowModel, openURL: @escaping (URL) -> Bool) {
        self.model = model
        self.openURL = openURL
        super.init(nibName: nil, bundle: nil)
        // Only what the shell itself shows: the page and its parts observe
        // their own models, and an update here lays the whole window out.
        observe(model)
        observe(model.privacy)
        observe(model.welcomeGuide)
        observe(model.menuEditor) { [weak self] in self?.schedulePresentationUpdate() }
        textScale = model.appearance.$textScale.removeDuplicates().dropFirst().sink { [weak self] _ in
            self?.setNeedsModelUpdate()
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// The initial first responder and the focus target for page selection.
    var selectedNavigationButton: NSView {
        navigation.buttons.first { $0.page == model.page } ?? navigation.buttons[0]
    }

    override func loadView() {
        let root = SettingsShellView()
        root.onLayout = { [weak self] in self?.layoutShell() }
        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        pageTitle.accessibilityKind = .heading
        pageTitle.tracking = HostStyle.Settings.pageTitleTracking
        stage.wantsLayer = true
        stage.layer?.cornerCurve = .continuous
        stage.layer?.masksToBounds = true
        stage.addSubview(wallpaper)

        let sidebar = NSViewController()
        sidebar.view = navigation
        let page = NSViewController()
        page.view = detail
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = HostStyle.Settings.sidebarWidth
        sidebarItem.maximumThickness = HostStyle.Settings.sidebarWidth
        sidebarItem.canCollapse = false
        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(NSSplitViewItem(viewController: page))
        addChild(split)
        applyModelState()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if !hasAppeared {
            hasAppeared = true
            model.menuEditor.refreshMenuSlots()
            focusNavigation()
        }
        applyModelState()
    }

    override func cancelOperation(_ sender: Any?) {
        if !dismissOpenMenuPanel() { super.cancelOperation(sender) }
    }

    @discardableResult
    func dismissOpenMenuPanel() -> Bool {
        guard model.isOpenMenuPanelOpen, !model.isQuitting else { return false }
        setPanelOpen(false, motion: .openClose)
        return true
    }

    override func applyModelState() {
        (view as? SettingsShellView)?.quitting = model.isQuitting
        if model.isQuitting {
            panelMotion = nil
            view.subviews.forEach { $0.removeFromSuperview() }
            panelLayer = nil
            (pageView as? SettingsEditorModeView)?.column.removeFromSuperview()
            pageView?.removeFromSuperview()
            pageView = nil
            displayedPage = nil
            presentations.update(over: self)
            return
        }

        if split.view.superview == nil {
            view.addSubview(split.view)
            detail.addSubview(stage)
            detail.addSubview(pageTitle)
        }
        let previousPage = displayedPage
        let page = model.page
        if page != previousPage {
            if previousPage?.showsEditorMode != true || !page.showsEditorMode {
                (pageView as? SettingsEditorModeView)?.column.removeFromSuperview()
                pageView?.removeFromSuperview()
                let content = makePage(for: page)
                pageView = content
                stage.addSubview(content)
                if let editor = content as? SettingsEditorModeView { detail.addSubview(editor.column) }
                navigation.buttons.last?.nextKeyView = content
                content.nextKeyView = navigation.buttons.first
            }
            pageTitle.text = page.title
            wallpaper.soft = !page.showsEditorMode
            wallpaper.isHidden = !page.showsEditorMode
            stage.layer?.cornerRadius = page.showsEditorMode ? HostStyle.Settings.Radius.x2l : 0
            displayedPage = page
            for button in navigation.buttons {
                button.setSelected(button.page == page, animated: previousPage != nil && view.window?.isVisible == true)
            }
        }

        navigation.statusBar.isPanelOpen = model.isOpenMenuPanelOpen
        updateOpenMenuPanel(motion: panelMotion)
        panelMotion = nil
        if model.privacy.permissionGuidePresented && !model.welcomeGuide.isPresented {
            if permissionBanner.superview == nil {
                if let panelLayer {
                    view.addSubview(permissionBanner, positioned: .below, relativeTo: panelLayer)
                } else {
                    view.addSubview(permissionBanner)
                }
            }
        } else {
            permissionBanner.removeFromSuperview()
        }
        layoutShell()
        if page != previousPage { focusNavigation() }
        schedulePresentationUpdate()
    }

    private func schedulePresentationUpdate() {
        // AppKit creates and positions the sheet's window outside layout.
        guard !presentationUpdateScheduled else { return }
        presentationUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            presentationUpdateScheduled = false
            presentations.update(over: self)
        }
    }

    /// Also used by the window controller after selection and presentation.
    func focusNavigation() {
        guard !model.isQuitting, let window = view.window else { return }
        let button = selectedNavigationButton
        window.initialFirstResponder = button
        window.makeFirstResponder(button)
    }

    private func select(_ page: SettingsPage) {
        model.selectPage(page)
        applyModelState()
        focusNavigation()
    }

    private func makePage(for page: SettingsPage) -> NSView {
        switch page {
        case .general: GeneralSettingsPageView(model: model)
        case .menu, .appearance: SettingsEditorModeView(model: model)
        case .privacyAndPermissions: PrivacySettingsPageView(model: model, openURL: openURL)
        case .about: AboutSettingsPageView(metadata: model.metadata, activation: model.activation, updates: model.spinnetUpdates,
                                                    openURL: openURL)
        }
    }

    private func layoutShell() {
        guard !model.isQuitting, split.view.superview != nil else { return }
        let size = view.bounds.size
        split.view.frame = view.bounds
        split.view.layoutSubtreeIfNeeded()
        // Form pages keep the header band. Stage pages start at the window inset.
        let header = HostStyle.Settings.headerHeight
        let bounds = detail.bounds
        if let editor = pageView as? SettingsEditorModeView {
            let inset = HostStyle.Settings.stageInset
            let columnWidth = HostStyle.Settings.sideColumnWidth
            let columnX = bounds.width - HostStyle.Settings.Space.s5 - columnWidth
            let columnTop = HostStyle.Settings.stageColumnTitleTop
            editor.column.frame = NSRect(x: columnX, y: columnTop, width: columnWidth,
                                         height: max(0, bounds.height - columnTop - inset))
            stage.frame = NSRect(x: inset, y: inset,
                                 width: max(0, columnX - HostStyle.Settings.Space.s4 - inset),
                                 height: max(0, bounds.height - 2 * inset))
        } else {
            stage.frame = NSRect(x: 0, y: header, width: bounds.width, height: max(0, bounds.height - header))
        }
        wallpaper.frame = stage.bounds
        pageView?.frame = stage.bounds

        let scale = CGFloat(model.appearance.textScale)
        let stageInfo = SettingsStageInfo(size: stage.bounds.size, soft: wallpaper.soft)
        let environment = view.hostEnvironment
        if environment.textScale != scale || environment.settingsStage != stageInfo || environment.settingsStageSpace !== stage {
            view.updateHostEnvironment {
                $0.textScale = scale
                $0.settingsStage = stageInfo
                $0.settingsStageSpace = stage
            }
        }
        let titleSize = pageTitle.intrinsicContentSize
        switch displayedPage {
        case .menu:
            pageTitle.frame = .zero
        case .appearance:
            let x = bounds.width - HostStyle.Settings.Space.s5 - HostStyle.Settings.sideColumnWidth + HostStyle.Settings.Space.s1
            pageTitle.frame = NSRect(x: x, y: HostStyle.Settings.stageColumnTitleTop,
                                     width: titleSize.width, height: titleSize.height)
        default:
            pageTitle.frame = NSRect(x: HostStyle.Settings.Space.s5, y: detail.pixelRounded((header - titleSize.height) / 2),
                                     width: titleSize.width, height: titleSize.height)
        }
        panelLayer?.frame = view.bounds
        if permissionBanner.superview != nil {
            let fitting = permissionBanner.fittingSize
            permissionBanner.frame = NSRect(x: size.width - 16 - fitting.width, y: size.height - 16 - fitting.height,
                                            width: fitting.width, height: fitting.height)
        }
    }

    private func setPanelOpen(_ open: Bool, motion: HostMotion) {
        guard model.isOpenMenuPanelOpen != open else { return }
        panelMotion = motion
        model.isOpenMenuPanelOpen = open
        applyModelState()
    }

    private func updateOpenMenuPanel(motion: HostMotion?) {
        if model.isOpenMenuPanelOpen {
            if panelLayer == nil {
                let layer = SettingsOpenMenuPanelLayer(
                    content: OpenMenuPanelView(trigger: model.trigger, privacy: model.privacy,
                                               onMouseCaptureChanged: model.onMouseCaptureChanged,
                                               openAccessibilitySettings: { [weak self] in
                        self?.openAccessibilitySettings()
                    }, onPointerLeft: { [weak self] in self?.setPanelOpen(false, motion: .settle) },
                    onExit: { [weak self] in self?.setPanelOpen(false, motion: .openClose) }),
                    onOutsideClick: { [weak self] in self?.setPanelOpen(false, motion: .openClose) })
                panelLayer = layer
                view.addSubview(layer, positioned: .above, relativeTo: nil)
                layer.frame = view.bounds
                layer.layoutSubtreeIfNeeded()
            }
            panelLayer?.open(motion: motion)
        } else if let layer = panelLayer, !layer.isClosing || motion != nil {
            layer.close(motion: motion) { [weak self, weak layer] in
                guard let self, let layer, self.panelLayer === layer, !self.model.isOpenMenuPanelOpen else { return }
                layer.removeFromSuperview()
                self.panelLayer = nil
            }
        }
    }

    private func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        _ = openURL(url)
    }
}

private final class SettingsShellView: HostView {
    // Keep the window content in AppKit's coordinate system. Each drawn
    // surface below it can still lay out from its own top-left corner.
    override var isFlipped: Bool { false }

    var onLayout: (() -> Void)?
    var quitting = false { didSet { if quitting != oldValue { refreshLayerColors() } } }

    override func layout() {
        super.layout()
        onLayout?()
    }

    override func updateLayerColors() {
        withoutLayerActions {
            layer?.backgroundColor = (quitting ? NSColor.windowBackgroundColor : HostStyle.Chrome.window).cgColor
        }
    }
}
