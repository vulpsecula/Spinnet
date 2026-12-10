import AppKit
import SpinnetCore

final class WelcomeGuideSheetViewController: HostViewController {
    private let guide: WelcomeGuideModel
    private let officialPlugins: OfficialPluginInstallModel
    private let privacy: PrivacyPermissionsModel
    private let trigger: MenuTriggerModel
    private let appearance: MenuAppearanceModel?
    private let openURL: (URL) -> Bool
    private let openAccessibilitySettings: () -> Void
    private let onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)?
    private let offersStarterMenu: () -> Bool
    private let continueGuide: () -> Void

    private var content: WelcomeGuideSheetContentView { view as! WelcomeGuideSheetContentView }
    private var step: WelcomeGuideStep?
    private var permissionPoll: Timer?
    private var reviewPresenter: HostSheetPresenter?
    private var presentedReview: PendingPluginInstallation?
    private var closingReview = false
    private var isDisappearing = false

    convenience init(model: SettingsWindowModel, openURL: @escaping (URL) -> Bool,
                     openAccessibilitySettings: @escaping () -> Void) {
        self.init(guide: model.welcomeGuide, officialPlugins: model.officialPlugins, privacy: model.privacy,
                  trigger: model.trigger, appearance: model.appearance, openURL: openURL,
                  openAccessibilitySettings: openAccessibilitySettings, onMouseCaptureChanged: model.onMouseCaptureChanged,
                  offersStarterMenu: { model.offersStarterMenu }, continueGuide: model.continueWelcomeGuide)
    }

    init(guide: WelcomeGuideModel, officialPlugins: OfficialPluginInstallModel,
         privacy: PrivacyPermissionsModel, trigger: MenuTriggerModel, appearance: MenuAppearanceModel? = nil,
         openURL: @escaping (URL) -> Bool, openAccessibilitySettings: @escaping () -> Void,
         onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)? = nil,
         offersStarterMenu: @escaping () -> Bool, continueGuide: @escaping () -> Void) {
        self.guide = guide
        self.officialPlugins = officialPlugins
        self.privacy = privacy
        self.trigger = trigger
        self.appearance = appearance
        self.openURL = openURL
        self.openAccessibilitySettings = openAccessibilitySettings
        self.onMouseCaptureChanged = onMouseCaptureChanged
        self.offersStarterMenu = offersStarterMenu
        self.continueGuide = continueGuide
        super.init(nibName: nil, bundle: nil)
        observe(guide)
        observe(officialPlugins)
        observe(privacy)
        if let appearance { observe(appearance) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        view = WelcomeGuideSheetContentView(onSkip: guide.skip, onBack: guide.back) { [weak self] in
            guard let self else { return }
            if guide.step == .finish { guide.complete() } else { continueGuide() }
        }
        preferredContentSize = WelcomeGuideSheetContentView.size
        content.onWindowChanged = { [weak self] in
            guard let self else { return }
            if self.view.window == nil { self.stopPermissionPoll() }
            self.setNeedsModelUpdate()
        }
        applyModelState()
    }

    override func applyModelState() {
        if let appearance {
            let scale = CGFloat(appearance.textScale)
            if view.hostEnvironment.textScale != scale {
                view.updateHostEnvironment { $0.textScale = scale }
            }
        }

        let current = guide.step
        if step != current {
            step = current
            content.show(current, body: makeStep(current))
        }
        (content.body as? WelcomeGuidePermissionsView)?.updatePermissions()
        (content.body as? WelcomeGuidePluginsView)?.updatePlugins()
        (content.body as? WelcomeGuideFinishView)?.updateChoices()
        let title = switch current {
        case .finish: localized("Open Menu Editor")
        case .officialPlugins: officialPlugins.continueTitle
        default: localized("Continue")
        }
        content.updateControls(back: guide.canGoBack, skip: current != .finish,
                               title: title, enabled: current != .finish || guide.canComplete)
        updatePermissionPoll()
        updateReview()
    }

    private func makeStep(_ step: WelcomeGuideStep) -> NSView {
        switch step {
        case .welcome:
            PluginSheetStack([
                HostLabel(localized("Spinnet opens a radial Menu wherever you are. This guide sets up the System Permissions Spinnet needs and how you open the Menu, and installs Official Plugins.")),
                HostLabel(localized("You can change all of this later in Settings, and reopen this guide from General."),
                          color: .secondaryLabelColor)
            ], spacing: 16, fillsWidth: true)
        case .systemPermissions:
            WelcomeGuidePermissionsView(privacy: privacy, openURL: openURL)
        case .menuTrigger:
            WelcomeGuideTriggerView(trigger: trigger, privacy: privacy, onMouseCaptureChanged: onMouseCaptureChanged,
                                    openAccessibilitySettings: openAccessibilitySettings)
        case .officialPlugins:
            WelcomeGuidePluginsView(officialPlugins: officialPlugins)
        case .finish:
            WelcomeGuideFinishView(guide: guide, officialPlugins: officialPlugins, offersStarterMenu: offersStarterMenu)
        }
    }

    private var shouldPollPermissions: Bool {
        !isDisappearing && view.window != nil && guide.isPresented
            && (guide.step == .systemPermissions || guide.step == .menuTrigger)
    }

    private func stopPermissionPoll() {
        permissionPoll?.invalidate()
        permissionPoll = nil
    }

    private func updatePermissionPoll() {
        guard shouldPollPermissions else {
            stopPermissionPoll()
            return
        }
        guard permissionPoll == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.shouldPollPermissions else {
                    timer.invalidate()
                    self?.permissionPoll = nil
                    return
                }
                self.privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false)
            }
        }
        permissionPoll = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        isDisappearing = false
        setNeedsModelUpdate()
    }

    override func viewWillDisappear() {
        isDisappearing = true
        stopPermissionPoll()
        if let presentedReview, officialPlugins.pendingReview == presentedReview {
            officialPlugins.cancelReview()
        }
        closeReview()
        super.viewWillDisappear()
    }

    private func updateReview() {
        let next = guide.isPresented && !isDisappearing ? officialPlugins.pendingReview : nil
        if presentedReview != next { closeReview() }
        guard let next, let window = view.window, window.attachedSheet == nil, reviewPresenter == nil else { return }

        let presenter = HostSheetPresenter(onDidDismiss: { [weak self] in
            guard let self else { return }
            presentedReview = nil
            reviewPresenter = nil
            closingReview = false
            if officialPlugins.pendingReview == next { officialPlugins.cancelReview() }
            setNeedsModelUpdate()
        })
        reviewPresenter = presenter
        presentedReview = next
        presenter.update(isPresented: true, over: self) {
            PluginInstallSheetViewController(installation: next, appearance: appearance,
                                             onCancel: { [weak self] in self?.resolveReview(next, install: false) },
                                             onInstall: { [weak self] in self?.resolveReview(next, install: true) })
        }
    }

    private func resolveReview(_ review: PendingPluginInstallation, install: Bool) {
        guard !closingReview, officialPlugins.pendingReview == review else { return }
        if install { officialPlugins.confirmReview() } else { officialPlugins.cancelReview() }
    }

    private func closeReview() {
        guard let reviewPresenter, !closingReview else { return }
        closingReview = true
        reviewPresenter.update(isPresented: false, over: self) {
            preconditionFailure("Closing an Official Plugin installation review") // Not localized: an internal invariant
        }
    }
}

private final class WelcomeGuideSheetContentView: HostView {
    static let size = NSSize(width: 620, height: 600)
    private let indicator = pluginSheetLabel("", .caption, color: .secondaryLabelColor)
    private let title = HostLabel()
    private let divider = WelcomeGuideDivider()
    private let skip: PluginSheetButton
    private let back: PluginSheetButton
    private let next: PluginSheetButton
    private let controls: PluginSheetRow

    private(set) var body: NSView?
    var onWindowChanged: (() -> Void)?

    init(onSkip: @escaping () -> Void, onBack: @escaping () -> Void, onNext: @escaping () -> Void) {
        skip = PluginSheetButton(localized("Skip Welcome Guide"), action: onSkip)
        back = PluginSheetButton(localized("Back"), action: onBack)
        next = PluginSheetButton("", shortcut: .defaultAction, action: onNext)
        controls = PluginSheetRow([skip, PluginSheetRow.spacer(), back, next])
        super.init()
        frame.size = Self.size
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(localized("Welcome Guide"))
        title.accessibilityKind = .heading
        for child in [indicator, title, divider, controls] { addSubview(child) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { Self.size }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindowChanged?()
    }

    func show(_ step: WelcomeGuideStep, body: NSView) {
        self.body?.removeFromSuperview()
        self.body = body
        addSubview(body)
        let steps = WelcomeGuideStep.allCases
        let index = steps.firstIndex(of: step) ?? 0
        indicator.attributedText = NSAttributedString(string: localized("Step \(index + 1) of \(steps.count)"),
                                                       attributes: [.font: PluginSheetTypography.caption.font])
        title.attributedText = NSAttributedString(string: step.title, attributes: [.font: NSFont.systemFont(ofSize: 22, weight: .semibold)])
        needsLayout = true
    }

    func updateControls(back showsBack: Bool, skip showsSkip: Bool, title: String, enabled: Bool) {
        guard back.isHidden == showsBack || skip.isHidden == showsSkip || next.title != title || next.isEnabled != enabled else { return }
        back.isHidden = !showsBack
        skip.isHidden = !showsSkip
        next.title = title
        next.isEnabled = enabled
        controls.needsLayout = true
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let inset: CGFloat = 28
        let spacing: CGFloat = 16
        let width = max(1, bounds.width - 2 * inset)
        let footerHeight = controls.size(forWidth: width).height
        let footerY = bounds.height - 14 - footerHeight
        controls.frame = NSRect(x: inset, y: footerY, width: width, height: footerHeight)
        let dividerHeight = divider.intrinsicContentSize.height
        divider.frame = NSRect(x: 0, y: footerY - 14 - dividerHeight, width: bounds.width, height: dividerHeight)

        var y = inset
        for label in [indicator, title] {
            let size = label.size(forWidth: width)
            label.frame = NSRect(origin: NSPoint(x: inset, y: y), size: size)
            y += size.height + spacing
        }
        body?.frame = NSRect(x: inset, y: y, width: width, height: max(0, divider.frame.minY - inset - y))
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .group }

    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: [indicator, title, body, controls].compactMap { $0 })
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.group.rawValue
        case .children: return accessibilityChildren()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}

/// The system Divider used in the guide's stacks.
final class WelcomeGuideDivider: HostView, PluginSheetMeasuring {
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }

    func size(forWidth width: CGFloat) -> NSSize { NSSize(width: width, height: intrinsicContentSize.height) }

    override func updateLayerColors() { needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        bounds.fill()
    }
}
