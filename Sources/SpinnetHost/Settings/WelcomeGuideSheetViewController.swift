import AppKit
import SpinnetCore

struct WelcomeGuideMenuSource {
    var offersStarterMenu: () -> Bool = { false }
    var stageSlots: () -> [EditorMenuSlot] = { [] }
    var practiceMenu: () -> WelcomeGuideMenu = { WelcomeGuideMenu() }
    var pluginIcon: (PluginID) -> MenuItemIcon? = { _ in nil }
    var preset: (PluginID) -> MenuItemPreset? = { _ in nil }
    var pluginVersion: (PluginID) -> String = { _ in "" }
    var addToMenu: (PluginID) -> Bool = { _ in false }
    var onPresetDrop: (String, Int) -> Bool = { _, _ in false }
    var onPresetInsert: (String, Int) -> Bool = { _, _ in false }
    var isMenuOpen: () -> Bool = { false }
}

final class WelcomeGuideSheetViewController: HostViewController {
    private let guide: WelcomeGuideModel
    private let officialPlugins: OfficialPluginInstallModel
    private let privacy: PrivacyPermissionsModel
    private let trigger: MenuTriggerModel
    private let appearance: MenuAppearanceModel?
    private let openURL: (URL) -> Bool
    private let openAccessibilitySettings: () -> Void
    private let onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)?
    private let menuSource: WelcomeGuideMenuSource
    private let continueGuide: () -> Void
    private let isAppActive: () -> Bool

    private var content: WelcomeGuideSheetContentView { view as! WelcomeGuideSheetContentView }
    private var step: WelcomeGuideStep?
    private var permissionPoll: Timer?
    private var copyPoll: Timer?
    private var autoContinue: Timer?
    private var leavesToUser = false
    private var reviewPresenter: HostSheetPresenter?
    private var presentedReview: [PendingPluginInstallation] = []
    private var closingReview = false
    private var isDisappearing = false

    convenience init(model: SettingsWindowModel, openURL: @escaping (URL) -> Bool,
                     openAccessibilitySettings: @escaping () -> Void) {
        self.init(guide: model.welcomeGuide, officialPlugins: model.officialPlugins, privacy: model.privacy,
                  trigger: model.trigger, appearance: model.appearance, openURL: openURL,
                  openAccessibilitySettings: openAccessibilitySettings, onMouseCaptureChanged: model.onMouseCaptureChanged,
                  menu: WelcomeGuideMenuSource(offersStarterMenu: { model.offersStarterMenu },
                                               stageSlots: { model.welcomeGuideStageSlots },
                                               practiceMenu: { model.welcomeGuideMenu },
                                               pluginIcon: { model.menuEditor.presetPreview(pluginID: $0.rawValue)?.icon },
                                               preset: { model.editor.installedPlugins.menuItemPreset($0) },
                                               pluginVersion: { model.editor.installedPlugins.manifest($0)?.version.description ?? "" },
                                               addToMenu: { model.addToMenuInWelcomeGuide($0) },
                                               onPresetDrop: { model.addToMenuInWelcomeGuide(PluginID($0), at: $1) },
                                               onPresetInsert: { model.menuEditor.insertPreset(pluginID: $0, at: $1) },
                                               isMenuOpen: { model.isMenuOpen() }),
                  continueGuide: model.continueWelcomeGuide)
        observe(model.menuEditor)
    }

    init(guide: WelcomeGuideModel, officialPlugins: OfficialPluginInstallModel,
         privacy: PrivacyPermissionsModel, trigger: MenuTriggerModel, appearance: MenuAppearanceModel? = nil,
         openURL: @escaping (URL) -> Bool, openAccessibilitySettings: @escaping () -> Void,
         onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)? = nil,
         menu: WelcomeGuideMenuSource = WelcomeGuideMenuSource(),
         isAppActive: @escaping () -> Bool = { NSApp.isActive }, continueGuide: @escaping () -> Void) {
        self.guide = guide
        self.officialPlugins = officialPlugins
        self.privacy = privacy
        self.trigger = trigger
        self.appearance = appearance
        self.openURL = openURL
        self.openAccessibilitySettings = openAccessibilitySettings
        self.onMouseCaptureChanged = onMouseCaptureChanged
        self.menuSource = menu
        self.continueGuide = continueGuide
        self.isAppActive = isAppActive
        super.init(nibName: nil, bundle: nil)
        observe(guide)
        observe(guide.practice)
        observe(officialPlugins)
        observe(privacy)
        observe(trigger)
        if let appearance { observe(appearance) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        view = WelcomeGuideSheetContentView(onStarterMenuChange: { [guide] in guide.menuStart = $0 ? .starterMenu : .empty },
                                            onSkip: guide.skip, onBack: guide.back) { [weak self] in
            guard let self else { return }
            if guide.step.isLast { guide.complete() } else { continueGuide() }
        }
        content.stage.onPresetDrop = menuSource.onPresetDrop
        content.stage.onPresetInsert = menuSource.onPresetInsert
        content.stage.presetPreview = { [menuSource] id in
            menuSource.preset(PluginID(id)).map { ($0.name, MenuItemIcon(preset: $0)) }
        }
        preferredContentSize = WelcomeGuideSheetContentView.size
        content.onWindowChanged = { [weak self] in
            guard let self else { return }
            if self.view.window == nil { self.stopPolls() }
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
        if current == .tryIt {
            guide.practice.setParts(menuSource.practiceMenu().practiceParts(accessibilityGranted: privacy.accessibilityPermissionGranted))
        } else {
            guide.practice.setParts([.openMenu])
        }
        updateStage(current)
        if step != current {
            step = current
            stopAutoContinue()
            // Going back to a finished step is to see or change it.
            leavesToUser = guide.cameBack && isStepDone
            show(current)
        }
        switch content.column {
        case let column as WelcomeGuidePermissionsView: column.updatePermissions()
        case let column as WelcomeGuideTriggerColumnView: column.updateTrigger()
        case let column as WelcomeGuidePluginsView: column.updatePlugins()
        case let column as WelcomeGuidePracticeView: column.updatePractice()
        case let column as WelcomeGuideAddPluginView: column.updatePlugin()
        default: break
        }
        if current == .addPlugin { content.stage.hint = addPluginHint }
        if let practice = content.stage.overlay as? WelcomeGuidePracticeStageView {
            practice.updatePractice()
            content.stage.setContent(guide.practice.parts.contains { $0 == .copy || $0 == .openLink } ? .none : .menu)
        }
        let title = switch current {
        case .moreActions: localized("Open Menu Editor")
        case .officialPlugins: officialPlugins.continueTitle
        default: localized("Continue")
        }
        content.updateControls(back: guide.canGoBack, skip: !current.isLast, title: title,
                               enabled: current != .officialPlugins || !officialPlugins.hasInstallsUnderWay)
        updatePermissionPoll()
        updateCopyPoll()
        updateReview()
        updateAutoContinue()
    }

    static let autoContinueDelay: TimeInterval = 1.2

    private var isStepDone: Bool {
        switch guide.step {
        case .welcome, .moreActions: false
        case .systemPermissions: PluginSystemPermission.allCases.allSatisfy(privacy.isGranted)
        case .menuTrigger: guide.practice.current == nil
        case .officialPlugins: officialPlugins.hasEveryStarter && !officialPlugins.hasInstallsUnderWay
        case .addPlugin: menuSource.practiceMenu().openLinkSlot != nil
        case .tryIt: guide.practice.current == nil && privacy.accessibilityPermissionGranted
        }
    }

    private func updateAutoContinue() {
        if guide.step == .officialPlugins, officialPlugins.canInstallSelected { leavesToUser = true }
        else if !isStepDone, guide.step != .officialPlugins { leavesToUser = false }
        guard isStepDone, !leavesToUser, !isDisappearing, view.window != nil, guide.isPresented else { return stopAutoContinue() }
        guard autoContinue == nil else { return }
        let timer = Timer(timeInterval: Self.autoContinueDelay, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                // An open Menu covers the guide, and so does the browser a
                // practice opened: the next step waits until it can be seen.
                guard !self.menuSource.isMenuOpen(), self.guide.step != .tryIt || self.isAppActive() else { return }
                self.stopAutoContinue()
                self.continueGuide()
            }
        }
        autoContinue = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopAutoContinue() {
        autoContinue?.invalidate()
        autoContinue = nil
    }

    private var addPluginHint: String {
        let plugin = OfficialPlugin.title(of: OfficialPlugin.smartJump)
        if menuSource.practiceMenu().openLinkSlot != nil { return localized("\(plugin) is on your Menu") }
        return menuSource.preset(OfficialPlugin.smartJump) == nil ? localized("This is your Menu")
            : localized("Drag \(plugin) here")
    }

    private func updateStage(_ step: WelcomeGuideStep) {
        let offers = step == .officialPlugins && menuSource.offersStarterMenu()
        content.stage.update(slots: menuSource.stageSlots(), appearance: appearance?.configuration ?? .defaultConfiguration,
                             starterMenu: offers ? guide.menuStart == .starterMenu : nil)
    }

    private func show(_ step: WelcomeGuideStep) {
        content.stage.onMoment = nil
        content.stage.onAct = nil
        let column: WelcomeGuideColumnView
        var stage = WelcomeGuideStageView.Content.menu
        var overlay: NSView?
        switch step {
        case .welcome:
            let welcome = WelcomeGuideWelcomeView()
            content.stage.onMoment = { [weak welcome] in welcome?.show($0) }
            column = welcome
            stage = .demonstration
        case .systemPermissions:
            column = WelcomeGuidePermissionsView(privacy: privacy, openURL: openURL)
        case .menuTrigger:
            column = WelcomeGuideTriggerColumnView(practice: guide.practice, trigger: trigger, privacy: privacy)
            stage = .none
            overlay = WelcomeGuideTriggerView(trigger: trigger, privacy: privacy, onMouseCaptureChanged: onMouseCaptureChanged,
                                              openAccessibilitySettings: openAccessibilitySettings)
        case .officialPlugins:
            column = WelcomeGuidePluginsView(officialPlugins: officialPlugins, installedIcon: menuSource.pluginIcon)
        case .addPlugin:
            column = WelcomeGuideAddPluginView(plugin: OfficialPlugin.all.first { $0.id == OfficialPlugin.smartJump }!,
                                               officialPlugins: officialPlugins, menu: menuSource)
            stage = .addPlugin
        case .moreActions:
            column = lessonColumn()
            stage = .lesson
        case .tryIt:
            column = WelcomeGuidePracticeView(practice: guide.practice, privacy: privacy, trigger: trigger,
                                              menu: menuSource.practiceMenu, openURL: openURL)
            stage = .none
            overlay = WelcomeGuidePracticeStageView(practice: guide.practice, trigger: trigger, privacy: privacy)
        }
        content.show(step, column: column)
        content.stage.show(stage, overlay: overlay)
    }

    private func lessonColumn() -> WelcomeGuideColumnView {
        let stage = content.stage
        let column = WelcomeGuideLessonView { [weak stage] in stage?.play(act: $0) }
        stage.onAct = { [weak column] in column?.show(act: $0) }
        return column
    }

    private var shouldPollPermissions: Bool {
        !isDisappearing && view.window != nil && guide.isPresented
            && [.systemPermissions, .menuTrigger, .tryIt].contains(guide.step)
    }

    private func stopPolls() {
        stopPermissionPoll()
        copyPoll?.invalidate()
        copyPoll = nil
        stopAutoContinue()
    }

    /// The clipboard has no notification of its changes, so its change count
    /// is read while a copy the user ran is on its way.
    private func updateCopyPoll() {
        guard !isDisappearing, view.window != nil, guide.isPresented, guide.practice.awaitsCopy else {
            copyPoll?.invalidate()
            copyPoll = nil
            return
        }
        guard copyPoll == nil else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                self.guide.practice.checkCopy()
            }
        }
        copyPoll = timer
        RunLoop.main.add(timer, forMode: .common)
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
                self.privacy.refreshSystemPermissionStatus()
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
        stopPolls()
        if !presentedReview.isEmpty, officialPlugins.pendingReview == presentedReview { officialPlugins.cancelReview() }
        closeReview()
        super.viewWillDisappear()
    }

    private func updateReview() {
        let next = guide.isPresented && [.officialPlugins, .addPlugin].contains(guide.step) && !isDisappearing ? officialPlugins.pendingReview : []
        if presentedReview != next { closeReview() }
        guard !next.isEmpty, let window = view.window, window.attachedSheet == nil, reviewPresenter == nil else { return }

        let presenter = HostSheetPresenter(onDidDismiss: { [weak self] in
            guard let self else { return }
            presentedReview = []
            reviewPresenter = nil
            closingReview = false
            if officialPlugins.pendingReview == next { officialPlugins.cancelReview() }
            setNeedsModelUpdate()
        })
        reviewPresenter = presenter
        presentedReview = next
        presenter.update(isPresented: true, over: self) {
            PluginReviewSheetViewController(installations: next, appearance: appearance,
                                            onCancel: { [weak self] in self?.resolveReview(next, installs: false) },
                                            onInstall: { [weak self] in self?.resolveReview(next, installs: true) })
        }
    }

    private func resolveReview(_ review: [PendingPluginInstallation], installs: Bool) {
        guard !closingReview, officialPlugins.pendingReview == review else { return }
        if installs { officialPlugins.confirmReview() } else { officialPlugins.cancelReview() }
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
    static let size = NSSize(width: 960, height: 640)
    private let indicator = HostLabel(style: HostStyle.Settings.Font.caption, color: HostStyle.Chrome.secondary)
    private var ring: PluginSlotLocatorView?
    private let title = HostLabel(style: HostStyle.Settings.Font.pageTitle)
    private let scrollView = HostScrollView()
    private let document = HostView()
    private let skip: PanelPillButton
    private let back: PanelPillButton
    private let next: PanelPillButton
    let stage: WelcomeGuideStageView

    private(set) var column: WelcomeGuideColumnView?
    var onWindowChanged: (() -> Void)?

    init(onStarterMenuChange: @escaping (Bool) -> Void, onSkip: @escaping () -> Void, onBack: @escaping () -> Void,
         onNext: @escaping () -> Void) {
        stage = WelcomeGuideStageView(onStarterMenuChange: onStarterMenuChange)
        skip = PanelPillButton(title: localized("Skip"), prominent: false, action: onSkip)
        skip.setAccessibilityLabel(localized("Skip Welcome Guide"))
        back = PanelPillButton(title: localized("Back"), prominent: false, action: onBack)
        next = PanelPillButton(title: "", prominent: true, action: onNext)
        next.isDefault = true
        super.init()
        frame.size = Self.size
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(localized("Welcome Guide"))
        title.accessibilityKind = .heading
        document.setAccessibilityElement(false)
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.documentView = document
        scrollView.installHostScroller()
        for child in [stage, title, indicator, scrollView, skip, back, next] { addSubview(child) }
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

    func show(_ step: WelcomeGuideStep, column: WelcomeGuideColumnView) {
        self.column?.removeFromSuperview()
        self.column = column
        column.onHeightChange = { [weak self] in self?.needsLayout = true }
        document.addSubview(column)
        let steps = WelcomeGuideStep.allCases
        let index = steps.firstIndex(of: step) ?? 0
        indicator.text = localized("Step \(index + 1) of \(steps.count)")
        ring?.removeFromSuperview()
        let ring = PluginSlotLocatorView(slotCount: steps.count, litSlots: Array(1...(index + 1)), side: 16)
        addSubview(ring)
        self.ring = ring
        title.text = step == .welcome ? localized("Welcome Guide") : step.title
        needsLayout = true
        layoutSubtreeIfNeeded()
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func updateControls(back showsBack: Bool, skip showsSkip: Bool, title: String, enabled: Bool) {
        back.isHidden = !showsBack
        skip.isHidden = !showsSkip
        next.title = title
        next.isEnabled = enabled
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.stageInset
        let width = HostStyle.Settings.sideColumnWidth
        let x = bounds.width - HostStyle.Settings.Space.s5 - width
        stage.frame = NSRect(x: inset, y: inset, width: x - HostStyle.Settings.Space.s4 - inset,
                             height: bounds.height - 2 * inset)

        let titleSize = title.size(forWidth: width)
        title.frame = NSRect(x: x + HostStyle.Settings.Space.s1, y: HostStyle.Settings.stageColumnTitleTop,
                             width: titleSize.width, height: titleSize.height)
        let step = indicator.size(forWidth: width)
        let middle = title.frame.midY
        indicator.frame = NSRect(x: x + width - HostStyle.Settings.Space.s2 - step.width, y: pixelRounded(middle - step.height / 2),
                                 width: step.width, height: step.height)
        ring?.frame = NSRect(x: indicator.frame.minX - HostStyle.Settings.Space.s2 - 16, y: pixelRounded(middle - 8), width: 16, height: 16)

        let footerInset = HostStyle.Settings.Space.s5
        var right = x + width
        let footerHeight = next.intrinsicContentSize.height
        let footerY = bounds.height - footerInset - footerHeight
        for button in [next, back] where !button.isHidden {
            let size = button.intrinsicContentSize
            button.frame = NSRect(x: right - size.width, y: footerY, width: size.width, height: size.height)
            right = button.frame.minX - HostStyle.Settings.Space.s2
        }
        skip.frame = NSRect(origin: NSPoint(x: x, y: footerY), size: skip.intrinsicContentSize)

        let top = max(HostStyle.Settings.stageColumnContentTop, title.frame.maxY + HostStyle.Settings.Space.s3)
        scrollView.frame = NSRect(x: x, y: top, width: width + inset, height: max(0, footerY - HostStyle.Settings.Space.s3 - top))
        if let column {
            let height = column.contentHeight(forWidth: width)
            document.frame = NSRect(x: 0, y: 0, width: width + inset, height: max(height, scrollView.frame.height))
            column.frame = NSRect(x: 0, y: 0, width: width, height: height)
        }
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .group }

    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: [title, indicator, stage, scrollView, skip, back, next].filter { !$0.isHidden })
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
