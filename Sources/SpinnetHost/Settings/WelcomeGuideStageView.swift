import AppKit
import SpinnetCore

/// The moments of a run that the Welcome Guide's stage plays.
enum WelcomeGuideDemonstration {
    enum Moment: CaseIterable { case open, point, run }
}

/// The Welcome Guide's stage: the Menu as it is, or as the Starter Menu will
/// make it, over the same wallpaper as the Settings window. The guide lays
/// each step's own view over it.
final class WelcomeGuideStageView: HostView {
    enum Content: Equatable {
        /// The pointer opens the Menu, points at a Menu Item and runs it.
        case demonstration
        case menu
        /// The user's own Menu, which takes Plugins dragged onto it.
        case addPlugin
        /// A drawn screen, on which the pointer runs one Action after
        /// another.
        case lesson(WelcomeGuideLesson)
        /// Only the step's own view.
        case none
    }

    private(set) var content = Content.none
    private(set) var overlay: NSView?
    var onMoment: ((WelcomeGuideDemonstration.Moment?) -> Void)?
    /// The lesson is on another of its runs.
    var onAct: ((Int) -> Void)?
    /// What the Add a Plugin step's Menu does with a Plugin let go over it.
    var onPresetDrop: (String, Int) -> Bool = { _, _ in false }
    var onPresetInsert: (String, Int) -> Bool = { _, _ in false }
    var presetPreview: (String) -> (title: String, icon: MenuItemIcon)? = { _ in nil }
    /// One line at the stage's foot on the Add a Plugin step.
    var hint = "" {
        didSet {
            guard hint != oldValue, content == .addPlugin else { return }
            showChip(hint)
        }
    }

    private let wallpaper = SettingsStageView()
    private let scene = WelcomeGuideSceneView()
    private let menuGroup = WelcomeGuideMenuGroup()
    private let pointer = NSImageView()
    /// What ran; at the foot on a lesson, whose result is behind it.
    private let chip = StageHintChipView()
    private let starterSwitch: GlassStateSwitch
    private var menuStage: MenuEditorStageView?
    private var slots: [EditorMenuSlot] = []
    private var appearanceConfiguration = MenuAppearanceConfiguration.defaultConfiguration
    private var showsSwitch = false
    private var beat: Timer?
    private var demonstrated: Int?
    private var pointsAtSlot = false
    /// Where on the scene the pointer is, once its Menu closed.
    private var pointsAt: CGPoint?
    private var act = 0

    init(onStarterMenuChange: @escaping (Bool) -> Void) {
        starterSwitch = GlassStateSwitch(label: localized("The Menu starts with"), offTitle: localized("Empty Menu"),
                                         onTitle: localized("Starter Menu"), isOn: true, onChange: onStarterMenuChange)
        super.init()
        setAccessibilityElement(false)
        layer?.cornerRadius = HostStyle.Settings.Radius.x2l
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        pointer.image = NSCursor.arrow.image
        pointer.imageScaling = .scaleProportionallyUpOrDown
        pointer.setAccessibilityElement(false)
        pointer.wantsLayer = true
        chip.wantsLayer = true
        for view in [wallpaper, scene, menuGroup, pointer, chip, starterSwitch] as [NSView] { addSubview(view) }
        for view in [scene, menuGroup, pointer, chip, starterSwitch] as [NSView] { view.isHidden = true }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    deinit { beat?.invalidate() }

    func show(_ content: Content, overlay: NSView?) {
        self.overlay?.removeFromSuperview()
        self.overlay = overlay
        if let overlay { addSubview(overlay) }
        self.content = content
        act = 0
        if let lessonAct { scene.show(lessonAct.before, animated: false) }
        needsLayout = true
        restart()
    }

    /// Changes what stands behind the step's own view, which stays.
    func setContent(_ content: Content) {
        guard self.content != content else { return }
        self.content = content
        needsLayout = true
        restart()
    }

    func update(slots: [EditorMenuSlot], appearance: MenuAppearanceConfiguration, starterMenu: Bool?) {
        if let starterMenu, starterSwitch.isOn != starterMenu { starterSwitch.isOn = starterMenu }
        let shows = starterMenu != nil
        let medium = appearance.atMediumSize
        guard self.slots != slots || appearanceConfiguration != medium || showsSwitch != shows else { return }
        let moves = self.slots.count != slots.count
        self.slots = slots
        appearanceConfiguration = medium
        showsSwitch = shows
        starterSwitch.isHidden = !shows
        updateMenu()
        needsLayout = true
        if moves { restart() }
    }

    // MARK: The Menu

    private func updateMenu() {
        let slots = shownSlots
        guard content != .none, !slots.isEmpty, bounds.width > 0 else { return }
        let canvas = canvasFrame
        let takesPlugins = content == .addPlugin
        menuGroup.isReal = takesPlugins
        let inputs = MenuEditorStageInputs(
            slots: slots, selectedIndex: 0, appearance: appearanceConfiguration, mode: .editor,
            allowsEditing: false, allowsArrangement: takesPlugins,
            centre: lessonAct?.front.centre ?? .defaultMenu,
            previewScale: MenuEditorModel.previewScale, previewCanvasDiameter: canvas.width, drawsAtMenuSize: true,
            takesPresetsOnly: takesPlugins,
            backdrop: .init(size: bounds.size, origin: CGPoint(x: -canvas.minX, y: -canvas.minY), dark: effectiveAppearance.isDark),
            onSelection: { _ in }, onEdit: { _ in }, onSlotDelete: { _ in }, onSlotEmpty: { _ in }, onSlotReset: { _ in },
            onPresetDrop: onPresetDrop, onPresetInsert: onPresetInsert, onSlotDrop: { _, _ in false },
            presetPreview: presetPreview)
        if let menuStage {
            inputs.updateStage(menuStage)
        } else {
            let stage = inputs.makeStage()
            menuGroup.addSubview(stage)
            menuStage = stage
        }
        menuGroup.frame = canvas
        menuStage?.frame = menuGroup.bounds
        let demonstrates = plays
        if let menu = menuStage?.menuView, menu.isDemonstration != demonstrates {
            // The Slot the drawn pointer raised settles with it.
            menu.demonstrate(nil)
            menu.isDemonstration = demonstrates
        }
    }

    private var playsMotion: Bool { window != nil && !FlowingStageLayerView.isStill }

    /// Whether the drawn pointer runs the Menu.
    private var plays: Bool { content == .demonstration || lessonAct != nil }

    private var lessonAct: WelcomeGuideLesson.Act? {
        guard case .lesson(let lesson) = content else { return nil }
        return lesson.acts[act]
    }

    private var shownSlots: [EditorMenuSlot] { lessonAct?.front.slots ?? slots }

    private var menuCentre: CGPoint {
        // The switch takes the foot, so the Menu moves up by half of it.
        let lift = showsSwitch ? (HostStyle.Settings.Space.s5 + starterSwitch.intrinsicContentSize.height) / 2 : 0
        return CGPoint(x: pixelRounded(bounds.midX), y: pixelRounded(bounds.midY - lift))
    }

    private var canvasFrame: NSRect {
        let side = bounds.width
        return NSRect(x: menuCentre.x - side / 2, y: menuCentre.y - side / 2, width: side, height: side)
    }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }
        if hostEnvironment.settingsStageSpace !== self || hostEnvironment.settingsStage.size != bounds.size {
            updateHostEnvironment {
                $0.settingsStage = SettingsStageInfo(size: bounds.size, soft: false)
                $0.settingsStageSpace = self
            }
        }
        chip.setStageSpace(self)
        wallpaper.frame = bounds
        scene.footInset = chip.intrinsicContentSize.height + HostStyle.Settings.Space.s4
        scene.frame = bounds
        overlay?.frame = bounds
        updateMenu()
        let chipSize = chip.intrinsicContentSize
        let chipY = content == .demonstration ? bounds.midY - chipSize.height / 2
            : bounds.height - (content == .addPlugin ? HostStyle.Settings.Space.s5 : HostStyle.Settings.Space.s3) - chipSize.height
        chip.frame = NSRect(x: pixelRounded(bounds.midX - chipSize.width / 2), y: pixelRounded(chipY),
                            width: chipSize.width, height: chipSize.height)
        let size = starterSwitch.intrinsicContentSize
        starterSwitch.frame = NSRect(x: pixelRounded(bounds.midX - size.width / 2),
                                     y: bounds.height - HostStyle.Settings.Space.s5 - size.height, width: size.width, height: size.height)
        // Before its first layout there was no Menu to run.
        if beat == nil, content == .demonstration || lessonAct != nil && playsMotion { restart() }
        else { placePointer() }
    }

    override func updateLayerColors() { needsLayout = true }

    // MARK: The demonstration

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        restart()
    }

    private var occupied: [Int] { slots.indices.filter { !slots[$0].presentation.isEmpty } }

    /// Plays one run of the lesson, and goes on from there.
    func play(act: Int) {
        guard case .lesson(let lesson) = content, lesson.acts.indices.contains(act) else { return }
        self.act = act
        restart()
    }

    /// Starts the step's picture over: playing in a window, or one still
    /// frame of it under Reduce Motion.
    private func restart() {
        beat?.invalidate()
        beat = nil
        updateMenu()
        for view in [menuGroup, pointer, chip] as [NSView] { view.layer?.removeAllAnimations() }
        chip.isHidden = true
        chip.alphaValue = 0
        menuGroup.isHidden = content == .none
        menuGroup.alphaValue = 1
        pointer.isHidden = !plays || content == .demonstration && occupied.isEmpty
        pointsAt = nil
        scene.isHidden = lessonAct == nil
        if content == .addPlugin { showChip(hint) }
        if let lessonAct {
            onAct?(act)
            guard !playsMotion else { return play(.open) }
            // Still, a lesson shows what the Action leaves behind.
            menuGroup.isHidden = true
            pointer.isHidden = true
            if let result = lessonAct.after.last { scene.show(result, animated: false) }
            showChip(lessonAct.title)
            return
        }
        guard content == .demonstration, let first = occupied.first else { return }
        demonstrated = first
        if window == nil || FlowingStageLayerView.isStill {
            pointsAtSlot = true
            placePointer()
            menuStage?.menuView.demonstrate(first)
            onMoment?(nil)
        } else {
            play(.open)
        }
    }

    private func play(_ moment: WelcomeGuideDemonstration.Moment) {
        guard plays, let index = lessonAct?.slot ?? demonstrated, let menu = menuStage?.menuView else { return }
        onMoment?(moment)
        switch moment {
        case .open:
            menu.demonstrate(nil)
            pointsAtSlot = false
            pointsAt = nil
            menuGroup.alphaValue = 0
            if let lessonAct {
                HostMotion.layout.animate { pointer.animator().frame = pointerFrame }
                scene.show(lessonAct.before, animated: true)
                // What the Action starts from is seen before the Menu
                // covers it.
                schedule(0.9) { $0.openMenu(for: 0.7) }
            } else {
                placePointer()
                openMenu(for: 1.5)
            }
        case .point:
            pointsAtSlot = true
            HostMotion.layout.animate { pointer.animator().frame = pointerFrame }
            // It rises as the pointer reaches it.
            schedule(0.22) { stage in
                menu.demonstrate(index)
                stage.schedule(stage.lessonAct == nil ? 1.6 : 1.1) { $0.play(.run) }
            }
        case .run:
            menu.demonstrate(index, pressed: true)
            schedule(0.18) { stage in
                HostMotion.openClose.animate { stage.menuGroup.animator().alphaValue = 0 }
                if let lessonAct = stage.lessonAct {
                    stage.showChip(lessonAct.title)
                    stage.showResults(lessonAct.after[...])
                    return
                }
                stage.showChip(localized("\(stage.slots[index].presentation.title), done"))
                stage.schedule(1.9) { stage in
                    HostMotion.openClose.animate { stage.chip.animator().alphaValue = 0 }
                    // The next round points somewhere else on the ring.
                    let occupied = stage.occupied
                    if let place = occupied.firstIndex(of: index) {
                        stage.demonstrated = occupied[(place + 2) % occupied.count]
                    }
                    stage.schedule(0.5) { $0.play(.open) }
                }
            }
        }
    }

    private func openMenu(for seconds: TimeInterval) {
        HostMotion.openClose.animate { menuGroup.animator().alphaValue = 1 }
        schedule(seconds) { $0.play(.point) }
    }

    /// Plays what the Action does, then goes on to the lesson's next run.
    private func showResults(_ results: ArraySlice<WelcomeGuideScene>) {
        guard let result = results.first else {
            schedule(1.4) { stage in
                guard case .lesson(let lesson) = stage.content else { return }
                HostMotion.openClose.animate { stage.chip.animator().alphaValue = 0 }
                stage.act = (stage.act + 1) % lesson.acts.count
                stage.updateMenu()
                stage.onAct?(stage.act)
                stage.play(.open)
            }
            return
        }
        scene.show(result, animated: true)
        schedule(0.9) { stage in
            guard let target = stage.scene.pointerTarget else { return stage.showResults(results.dropFirst()) }
            stage.pointsAt = stage.convert(target, from: stage.scene)
            HostMotion.layout.animate { stage.pointer.animator().frame = stage.pointerFrame }
            stage.schedule(0.9) { $0.showResults(results.dropFirst()) }
        }
    }

    private func showChip(_ text: String) {
        chip.text = text
        chip.isHidden = text.isEmpty
        needsLayout = true
        layoutSubtreeIfNeeded()
        guard plays, playsMotion else {
            chip.alphaValue = 1
            return
        }
        HostMotion.openClose.animate { chip.animator().alphaValue = 1 }
    }

    private func schedule(_ delay: TimeInterval, _ next: @escaping (WelcomeGuideStageView) -> Void) {
        beat?.invalidate()
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.window != nil else { return }
                next(self)
            }
        }
        beat = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func placePointer() {
        guard plays else { return }
        pointer.frame = pointerFrame
    }

    /// The drawn pointer's tip is at the Menu's centre, where the real one
    /// is as the Menu opens, or on the Slot.
    private var pointerFrame: NSRect {
        let cursor = NSCursor.arrow
        // Larger than life, to be found on the stage.
        let scale: CGFloat = 1.4
        var tip = menuCentre
        if let pointsAt {
            tip = pointsAt
        } else if pointsAtSlot, let index = lessonAct?.slot ?? demonstrated, let layout = menuStage?.menuView.geometryLayout, index < layout.itemCount {
            // The layout's y runs upwards, the stage's downwards.
            let point = layout.itemCenter(index: index, center: .zero)
            // Nearer the centre than the icon and the name, which stay readable.
            let reach = 1 - 40 / max(layout.itemCenterRadius, 80)
            tip = CGPoint(x: tip.x + point.x * reach, y: tip.y - point.y * reach)
        }
        return NSRect(x: tip.x - cursor.hotSpot.x * scale, y: tip.y - cursor.hotSpot.y * scale,
                      width: cursor.image.size.width * scale, height: cursor.image.size.height * scale)
    }
}

/// The preview Menu is a picture: VoiceOver reads the step's column.
private final class WelcomeGuideMenuGroup: HostView {
    /// Plugins can be dragged onto it.
    var isReal = false

    override init() {
        super.init()
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { isReal ? super.hitTest(point) : nil }
    override func accessibilityChildren() -> [Any]? { [] }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return [] }
        return super.accessibilityAttributeValue(attribute)
    }
}
