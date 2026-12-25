import AppKit
import Combine
import SpinnetCore

/// The Menu and Appearance pages share their stage and replace its contents
/// when the selected page changes.
final class SettingsEditorModeView: HostView {
    private let model: SettingsWindowModel
    private var editor: MenuEditorModel { model.menuEditor }
    private var page: SettingsPage?
    private var libraryRefreshToken: Int?
    private var panel: NSView?
    private var tools: SettingsStageActionsView?
    private var appSwitcher: MenuAppSwitcherButton?
    private var stageIsDirty = true
    private(set) var stage: MenuEditorStageView?

    private let stageGroup = PluginLibraryLayout()
    let column = PluginLibraryLayout()
    private let hint = StageHintChipView()
    private let removeWell = SlotRemoveWellView()

    private var slotDragPhase: RadialMenuView.SlotDragPhase?
    private var shortcutMonitor: Any?
    private var librarySelection: AnyCancellable?
    private var menuSizeDrags: AnyCancellable?
    private var hintVisible = true
    private var wellVisible = false

    init(model: SettingsWindowModel) {
        self.model = model
        super.init()
        setAccessibilityElement(false)
        stageGroup.group(localized("Editor Mode"))
        for view in [stageGroup, hint, removeWell] { addSubview(view) }
        removeWell.isHidden = true

        observe(model)
        observe(model.appearance)
        observe(model.trigger)
        observe(model.privacy)
        observe(model.menuEditor)
        observe(model.pluginRepositories)
        librarySelection = model.menuEditor.libraryFollowsSelection.sink { [weak self] in
            (self?.panel as? PluginLibraryPanelView)?.followSelection()
        }
        // The one thing on the page a drag on Menu Size changes on its way.
        menuSizeDrags = model.appearance.menuSizeDrags.sink { [weak self] appearance in
            guard let self, page == .appearance else { return }
            stage?.menuView.showMenuSize(of: appearance)
        }
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        let changedPage = page != model.page
        if changedPage {
            stage?.removeFromSuperview()
            stage = nil
            panel?.removeFromSuperview()
            panel = nil
            tools?.removeFromSuperview()
            tools = nil
            appSwitcher?.removeFromSuperview()
            appSwitcher = nil
            libraryRefreshToken = nil
            page = model.page
            column.group(localized("\(model.page.title) Page Content"))
        }
        let isMenuPage = page == .menu
        if isMenuPage {
            if appSwitcher == nil {
                let switcher = MenuAppSwitcherButton(editor: editor)
                addSubview(switcher)
                appSwitcher = switcher
            }
            appSwitcher?.update()
            if tools == nil {
                let add = PluginLibraryGlyphView(.plus, size: 15, color: HostStyle.Chrome.label)
                let actions = SettingsStageActionsView(label: localized("Menu tools"), title: localized("Add empty Slot"),
                                                       content: add, iconOnly: true, action: editor.addEmptySlot,
                                                       undoLabel: localized("Undo Slot edit"), redoLabel: localized("Redo Slot edit"),
                                                       undo: editor.undoSlotEdit, redo: editor.redoSlotEdit)
                addSubview(actions)
                tools = actions
            }
            tools?.update(primaryEnabled: editor.menuSlots.count < 12 && editor.canArrangeSlots,
                          canUndo: editor.canUndoSlotEdit, canRedo: editor.canRedoSlotEdit)
            let inputs = libraryInputs()
            if let library = panel as? PluginLibraryPanelView {
                library.update(inputs)
            } else {
                let library = PluginLibraryPanelView(inputs: inputs)
                column.addSubview(library)
                library.autoresizingMask = [.width, .height]
                library.frame = column.bounds
                panel = library
            }
            if libraryRefreshToken != editor.refreshToken {
                libraryRefreshToken = editor.refreshToken
                if window != nil { refreshLibraryPermissions() }
            }
        } else if page == .appearance, panel == nil {
            let appearance = AppearanceSettingsPanelView(appearance: model.appearance, trigger: model.trigger)
            column.addSubview(appearance)
            appearance.autoresizingMask = [.width, .height]
            appearance.frame = column.bounds
            panel = appearance
        }
        if page == .appearance {
            if tools == nil {
                let reset = SettingsStageControlContent.label(localized("Reset"), style: HostStyle.Settings.Font.bodyStrong)
                let actions = SettingsStageActionsView(label: localized("Appearance tools"), title: localized("Reset Appearance"),
                                                       content: reset, action: model.appearance.reset,
                                                       undoLabel: localized("Undo Appearance change"),
                                                       redoLabel: localized("Redo Appearance change"),
                                                       undo: model.appearance.undo, redo: model.appearance.redo)
                addSubview(actions)
                tools = actions
            }
            tools?.update(primaryEnabled: model.appearance.canReset, canUndo: model.appearance.canUndo, canRedo: model.appearance.canRedo)
        }

        hint.isAppearancePreview = page == .appearance
        hint.text = stageHint
        updateDragViews(animated: !changedPage)
        stageIsDirty = true
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let shortcutMonitor {
            NSEvent.removeMonitor(shortcutMonitor)
            self.shortcutMonitor = nil
        }
        if window != nil {
            // Route Slot history before the main menu's text editing shortcuts.
            shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, window.isKeyWindow, event.window === window,
                      self.handleSlotHistoryShortcut(event) else { return event }
                return nil
            }
            if page == .menu { refreshLibraryPermissions() }
            updateDragViews(animated: false)
        }
    }

    deinit {
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
    }

    private func refreshLibraryPermissions() {
        // Match the Library appearing, outside the view's layout pass.
        DispatchQueue.main.async { [weak self] in
            guard let self, window != nil, page == .menu else { return }
            model.privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false)
        }
    }

    override func layout() {
        super.layout()
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }
        if hostEnvironment.settingsStageSpace == nil {
            updateHostEnvironment {
                $0.settingsStage = SettingsStageInfo(size: size, soft: false)
                $0.settingsStageSpace = self
            }
        } else if hostEnvironment.settingsStageSpace === self, hostEnvironment.settingsStage.size != size {
            updateHostEnvironment { $0.settingsStage = SettingsStageInfo(size: size, soft: false) }
        }
        let stageSpace = hostEnvironment.settingsStageSpace ?? self
        hint.setStageSpace(stageSpace)
        removeWell.setStageSpace(stageSpace)

        let isMenuPage = page == .menu
        let centre = CGPoint(x: pixelRounded(size.width / 2),
                             y: pixelRounded(size.height / 2 + (isMenuPage ? -12 : 18)))
        // The canvas takes what the stage has around the Menu's centre. The
        // Menu itself leaves room for its shadow and the hint under it: on the
        // Menu page for the chip that names a raised Slot's action, on the
        // Appearance page, which shows every Menu Size, for the stage's own.
        let canvas = max(1, min(Self.largestCanvas, 2 * min(centre.x, size.width - centre.x, centre.y, size.height - centre.y)))
        let menuRoom = isMenuPage ? RadialMenuView.roomForHint(in: canvas)
            : max(1, min(canvas - 2 * RadialMenuLayout.defaultOverlayPadding, 2 * (size.height - centre.y - 52)))
        let backdrop = MenuEditorStageView.Backdrop(size: size,
            origin: CGPoint(x: canvas / 2 - centre.x, y: canvas / 2 - centre.y),
            dark: effectiveAppearance.isDark)
        updateStage(canvas: canvas, backdrop: backdrop, editing: isMenuPage)
        stage?.menuView.previewRoom = menuRoom
        stageGroup.frame = centred(NSSize(width: canvas, height: canvas), at: centre)
        stage?.frame = stageGroup.bounds

        hint.frame = centred(hint.intrinsicContentSize, at: CGPoint(x: centre.x, y: size.height - (isMenuPage ? 33.5 : 30)))
        removeWell.frame = centred(removeWell.intrinsicContentSize, at: CGPoint(x: centre.x, y: size.height - 14 - 22))
        let inset = HostStyle.Settings.Space.s2
        if let tools {
            let fitting = tools.intrinsicContentSize
            tools.frame = NSRect(x: size.width - inset - fitting.width, y: inset, width: fitting.width, height: fitting.height)
        }
        if let appSwitcher {
            let fitting = appSwitcher.intrinsicContentSize
            let maximum = max(0, (tools?.frame.minX ?? size.width) - 2 * inset)
            appSwitcher.frame = NSRect(x: inset, y: inset, width: min(maximum, fitting.width), height: fitting.height)
        }
    }

    /// The Menu at its largest with the room its raised keys take.
    private static let largestCanvas = 2 * (MenuAppearanceConfiguration.largestOuterRadius + RadialMenuLayout.defaultOverlayPadding)

    private func centred(_ size: NSSize, at point: CGPoint) -> NSRect {
        NSRect(x: pixelRounded(point.x - size.width / 2), y: pixelRounded(point.y - size.height / 2),
               width: size.width, height: size.height)
    }

    private func updateStage(canvas: CGFloat, backdrop: MenuEditorStageView.Backdrop, editing: Bool) {
        guard stageIsDirty || stage?.backdrop != backdrop else { return }
        stageIsDirty = false
        let inputs = MenuEditorStageInputs(
            slots: editor.editorSlots,
            selectedIndex: editor.selectedMenuIndex,
            appearance: editing ? model.appearance.configuration.atMediumSize : model.appearance.configuration,
            mode: .editor,
            allowsEditing: editing,
            allowsArrangement: editor.canArrangeSlots,
            centre: editor.centre,
            previewScale: MenuEditorModel.previewScale,
            previewCanvasDiameter: canvas,
            drawsAtMenuSize: true,
            backdrop: backdrop,
            onSelection: editor.menuDidSelect,
            onEdit: editor.requestEdit,
            onSlotDelete: { [editor] in _ = editor.deleteSlot(at: $0) },
            onSlotEmpty: editor.emptySlot,
            onSlotReset: editor.resetSlotToDefault,
            onSlotAllow: { [weak model] in model?.allowAccess(forSlotAt: $0) },
            onPresetDrop: editor.placePreset,
            onPresetInsert: editor.insertPreset,
            onSlotDrop: { [editor] in editor.reorderSlots(ids: $0, selectedID: $1) },
            onSlotRemove: { [editor] in editor.deleteSlot(at: $0) },
            onSlotDragPhase: { [weak self] in self?.setSlotDragPhase($0) },
            presetPreview: { [editor] in editor.presetPreview(pluginID: $0) }
        )
        if let stage {
            inputs.updateStage(stage)
        } else {
            let stage = inputs.makeStage()
            stageGroup.addSubview(stage)
            self.stage = stage
        }
    }

    private var stageHint: String {
        guard page == .menu else {
            return localized("Preview in Editor Mode")
        }
        if let app = editor.editedApp {
            return localized("Editing \(app.name) · Default Slots follow the default Menu · Right-click a Slot to reset it")
        }
        return localized("Double-click a Slot to edit · Drag it off the Menu to remove · ⌘Z to undo")
    }

    private func setSlotDragPhase(_ phase: RadialMenuView.SlotDragPhase?) {
        guard slotDragPhase != phase else { return }
        slotDragPhase = phase
        updateDragViews(animated: true)
        needsLayout = true
    }

    private func updateDragViews(animated: Bool) {
        let phase = slotDragPhase
        let showsWell = page == .menu && phase != nil
        let showsHint = phase == nil
        if showsHint != hintVisible {
            hintVisible = showsHint
            transition(hint, shown: showsHint, offset: 0, animated: animated)
        }
        removeWell.isHot = phase == .removing
        if showsWell != wellVisible {
            wellVisible = showsWell
            transition(removeWell, shown: showsWell, offset: 30, animated: animated)
        }
    }

    private func transition(_ view: HostView, shown: Bool, offset: CGFloat, animated: Bool) {
        guard let layer = view.layer else { return }
        let opacity = layer.presentation()?.opacity ?? (view.isHidden ? 0 : layer.opacity)
        let translation = layer.presentation()?.transform.m42 ?? (view.isHidden ? offset : layer.transform.m42)
        layer.removeAnimation(forKey: "visibility")
        withoutLayerActions {
            layer.opacity = shown ? 1 : 0
            layer.transform = CATransform3DMakeTranslation(0, shown ? 0 : offset, 0)
        }
        guard animated, window?.isVisible == true else {
            view.isHidden = !shown
            return
        }
        view.isHidden = false
        let fade = HostMotion.settle.animation(keyPath: "opacity") as? CABasicAnimation
        fade?.fromValue = opacity
        fade?.toValue = layer.opacity
        let slide = HostMotion.settle.animation(keyPath: "transform.translation.y") as? CABasicAnimation
        slide?.fromValue = translation
        slide?.toValue = shown ? 0 : offset
        let group = CAAnimationGroup()
        group.animations = [fade, slide].compactMap { $0 }
        group.duration = max(fade?.duration ?? 0, slide?.duration ?? 0)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak view] in
            guard let view, let layer = view.layer, layer.animation(forKey: "visibility") == nil else { return }
            view.isHidden = layer.opacity == 0
        }
        layer.add(group, forKey: "visibility")
        CATransaction.commit()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleSlotHistoryShortcut(event) || super.performKeyEquivalent(with: event)
    }

    private func handleSlotHistoryShortcut(_ event: NSEvent) -> Bool {
        guard page == .menu, !isHiddenOrHasHiddenAncestor, !visibleRect.isEmpty,
              window?.firstResponder is NSTextView == false,
              event.charactersIgnoringModifiers?.lowercased() == "z" else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch modifiers {
        case .command where editor.canUndoSlotEdit: editor.undoSlotEdit()
        case [.command, .shift] where editor.canRedoSlotEdit: editor.redoSlotEdit()
        default: return false
        }
        return true
    }

    private func libraryInputs() -> PluginLibraryPanelView.Inputs {
        PluginLibraryPanelView.Inputs(
            editor: model.editor,
            app: editor.editedAppID,
            selectedMenuIndex: { [editor] in editor.selectedMenuIndex },
            libraryPresetsForQuery: editor.libraryPresets(matching:filter:),
            libraryFilters: editor.libraryFilters,
            onPresetPlacement: editor.placePreset,
            onInstallPlugin: editor.choosePluginPackage,
            pluginSource: model.pluginInstallationSource,
            usedSlots: editor.usedSlots(of:),
            onPluginSettings: { [privacy = model.privacy] in privacy.showPluginSettings($0) },
            hasPluginSettings: { [weak model] in model?.hasPluginSettings($0) ?? false },
            onAllowPlugin: { [privacy = model.privacy] in privacy.reviewAccess(of: $0) },
            addedHosts: { [privacy = model.privacy] in privacy.addedHTTPSHosts(for: $0) },
            requestedDetails: model.requestedPluginDetails,
            requestedDetailsShown: { [weak model] in model?.pluginDetailsShown() },
            recentUpdates: RecentPluginUpdates.Actions(
                icon: { [host = model.editor] in
                    let installed = host.installedPlugins
                    return installed.manifest($0).map { MenuItemIcon(manifest: $0, packageRoot: installed.packageRoot($0.id)) }
                },
                open: { [weak model] in model?.showPluginDetails($0) }
            ),
            onRemovePlugin: editor.requestPluginRemoval,
            refusedPluginsForQuery: editor.libraryRefusedPlugins(matching:),
            onRemoveRefusedPlugin: editor.requestPluginRemoval,
            onRemovePublishedPlugin: editor.requestPluginRemoval,
            pluginUpdates: model.pluginUpdates,
            repositories: model.pluginRepositories,
            tab: model.pluginsPanelTab,
            selectTab: { [model] in model.pluginsPanelTab = $0 }
        )
    }
}

extension StageGlassView {
    /// Keep the optional coordinate view on each glass reader. The stage
    /// dimensions and Text Size still come from the surrounding page.
    func setEditorStageSpace(_ space: NSView) {
        guard hostEnvironment.settingsStageSpace !== space else { return }
        updateHostEnvironment { $0.settingsStageSpace = space }
    }
}

/// The common inputs and callbacks for the original wrapper and the native page.
struct MenuEditorStageInputs {
    let slots: [EditorMenuSlot]
    let selectedIndex: Int
    let appearance: MenuAppearanceConfiguration
    let mode: RadialMenuPresentationMode
    let allowsEditing: Bool
    /// Whether Slots may be added, moved and deleted: only in the default
    /// Menu.
    let allowsArrangement: Bool
    /// What the centre shows: the edited App, or Spinnet for the default
    /// Menu.
    let centre: MenuEditorCentre
    let previewScale: CGFloat
    let previewCanvasDiameter: CGFloat
    var drawsAtMenuSize = false
    /// A preview that only takes Plugins from the Library.
    var takesPresetsOnly = false
    /// The stage behind the Menu, which its keys are glass over.
    var backdrop: MenuEditorStageView.Backdrop?
    let onSelection: (Int) -> Void
    let onEdit: (Int) -> Void
    let onSlotDelete: (Int) -> Void
    let onSlotEmpty: (Int) -> Void
    let onSlotReset: (Int) -> Void
    var onSlotAllow: (Int) -> Void = { _ in }
    let onPresetDrop: (String, Int) -> Bool
    let onPresetInsert: (String, Int) -> Bool
    let onSlotDrop: ([UUID], UUID) -> Bool
    var onSlotRemove: (Int) -> Bool = { _ in false }
    var onSlotDragPhase: (RadialMenuView.SlotDragPhase?) -> Void = { _ in }
    var presetPreview: (String) -> (title: String, icon: MenuItemIcon)? = { _ in nil }

    func makeStage() -> MenuEditorStageView {
        let view = RadialMenuView(
            slots: slots.map(\.presentation),
            mode: mode,
            allowsEditing: allowsEditing,
            previewScale: previewScale,
            previewCanvasDiameter: previewCanvasDiameter,
            drawsAtMenuSize: drawsAtMenuSize
        )
        applyCallbacks(to: view)
        view.updateEditorSlots(slots, appearance: appearance, allowsArrangement: allowsArrangement)
        view.showEditorCentre(centre)
        view.selectEditorItem(at: selectedIndex)
        let stage = MenuEditorStageView(menuView: view)
        stage.backdrop = backdrop
        return stage
    }

    func updateStage(_ stage: MenuEditorStageView) {
        if stage.backdrop != backdrop { stage.backdrop = backdrop }
        let nsView = stage.menuView
        applyCallbacks(to: nsView)
        nsView.updateEditorSlots(slots, appearance: appearance, allowsArrangement: allowsArrangement)
        nsView.showEditorCentre(centre)
        nsView.selectEditorItem(at: selectedIndex)
    }

    private func applyCallbacks(to view: RadialMenuView) {
        view.takesPresetsOnly = takesPresetsOnly
        guard mode == .editor, allowsEditing else {
            view.onEditorSelection = nil
            view.onEditorEditRequested = nil
            view.onEditorSlotDeleteRequested = nil
            view.onEditorSlotEmptyRequested = nil
            view.onEditorSlotResetRequested = nil
            view.onEditorSlotAllowRequested = nil
            view.onPresetDrop = takesPresetsOnly ? onPresetDrop : nil
            view.onPresetInsert = takesPresetsOnly ? onPresetInsert : nil
            view.onSlotDrop = nil
            view.onEditorSlotRemove = nil
            view.onSlotDragPhase = nil
            view.presetPreview = takesPresetsOnly ? presetPreview : nil
            return
        }
        view.onEditorSelection = onSelection
        view.onEditorEditRequested = onEdit
        view.onEditorSlotDeleteRequested = onSlotDelete
        view.onEditorSlotEmptyRequested = onSlotEmpty
        view.onEditorSlotResetRequested = onSlotReset
        view.onEditorSlotAllowRequested = onSlotAllow
        view.onPresetDrop = onPresetDrop
        view.onPresetInsert = onPresetInsert
        view.onSlotDrop = onSlotDrop
        view.onEditorSlotRemove = onSlotRemove
        view.onSlotDragPhase = onSlotDragPhase
        view.presetPreview = presetPreview
    }
}
