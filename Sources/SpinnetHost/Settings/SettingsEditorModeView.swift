import AppKit
import Combine
import SpinnetCore

final class SettingsEditorModeView: HostView {
    private let model: SettingsWindowModel
    private var editor: MenuEditorModel { model.menuEditor }
    private var page: SettingsPage?
    private var libraryRevision: Int?
    private var panel: NSView?
    private var tools: SettingsStageActionsView?
    private var appSwitcher: MenuAppSwitcherButton?
    private var stageIsDirty = true
    private(set) var stage: MenuEditorStageView?

    private let stageGroup = MenuStageViewport()
    private var previewScreen: CGRect?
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
        stageGroup.clipsToBounds = true
        for view in [stageGroup, hint, removeWell] { addSubview(view) }
        removeWell.isHidden = true

        observe(model)
        observe(model.appearance)
        observe(model.trigger)
        observe(model.privacy)
        observe(model.menuEditor)
        observe(model.pluginInstaller)
        observe(model.pluginRepositories)
        librarySelection = model.menuEditor.libraryFollowsSelection.sink { [weak self] in
            (self?.panel as? PluginLibraryPanelView)?.followSelection()
        }
        menuSizeDrags = model.appearance.menuSizeDrags.sink { [weak self] appearance in
            guard let self, page == .appearance else { return }
            stage?.menuView.showMenuSize(of: appearance)
            placeAppearancePreview()
        }
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        // AppKit can retain a removed editor while the next one is about
        // to receive a request for Plugin details. Only init runs offstage.
        guard page == nil || superview != nil else { return }
        let changedPage = page != model.page
        if changedPage {
            stageGroup.clearPreview()
            stage?.removeFromSuperview()
            stage = nil
            panel?.removeFromSuperview()
            panel = nil
            tools?.removeFromSuperview()
            tools = nil
            appSwitcher?.removeFromSuperview()
            appSwitcher = nil
            libraryRevision = nil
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
            tools?.update(primaryEnabled: editor.canAddSlot,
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
            if libraryRevision != model.pluginInstaller.revision {
                libraryRevision = model.pluginInstaller.revision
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
        let centre = NotificationCenter.default
        centre.removeObserver(self, name: NSWindow.didChangeScreenNotification, object: nil)
        centre.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
        previewScreen = nil
        if let shortcutMonitor {
            NSEvent.removeMonitor(shortcutMonitor)
            self.shortcutMonitor = nil
        }
        if let window {
            centre.addObserver(self, selector: #selector(screenChanged), name: NSWindow.didChangeScreenNotification, object: window)
            centre.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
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

    @objc private func screenChanged() {
        previewScreen = nil
        if page == .appearance { needsLayout = true }
    }

    deinit {
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
    }

    private func refreshLibraryPermissions() {
        // Match the Library appearing, outside the view's layout pass.
        DispatchQueue.main.async { [weak self] in
            guard let self, window != nil, page == .menu else { return }
            model.privacy.refreshSystemPermissionStatus()
        }
    }

    override func layout() {
        super.layout()
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let inheritedSpace = hostEnvironment.settingsStageSpace
        if inheritedSpace == nil {
            updateHostEnvironment { $0.trackSettingsStage(self, soft: false) }
        }
        let stageSpace = inheritedSpace ?? self
        hint.setStageSpace(stageSpace)
        removeWell.setStageSpace(stageSpace)

        let isMenuPage = page == .menu
        let centre = CGPoint(x: pixelRounded(size.width / 2),
                             y: pixelRounded(size.height / 2 + (isMenuPage ? -12 : 18)))
        let canvas = max(1, min(Self.largestCanvas, 2 * min(centre.x, size.width - centre.x, centre.y, size.height - centre.y)))
        updateStage(canvas: canvas, editing: isMenuPage)
        if isMenuPage {
            stage?.menuView.previewRoom = RadialMenuView.roomForHint(in: canvas)
            stageGroup.frame = centred(NSSize(width: canvas, height: canvas), at: centre)
            stage?.frame = stageGroup.bounds
            stage?.backdrop = .init(size: size, origin: CGPoint(x: canvas / 2 - centre.x, y: canvas / 2 - centre.y),
                                    dark: effectiveAppearance.isDark)
            hint.frame = centred(hint.intrinsicContentSize, at: CGPoint(x: centre.x, y: size.height - 33.5))
        } else {
            stageGroup.frame = bounds
            if previewScreen == nil { previewScreen = (window?.screen ?? NSScreen.main)?.usableFrame }
            stage?.menuView.previewAtActualSize(in: previewScreen ?? .infinite, mode: model.trigger.alternateActionMode,
                                                ringSlot: ringPreviewSlot)
            placeAppearancePreview()
        }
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

    private static let largestCanvas = 2 * (MenuAppearanceConfiguration.largestOuterRadius + RadialMenuLayout.defaultOverlayPadding)

    private func centred(_ size: NSSize, at point: CGPoint) -> NSRect {
        NSRect(x: pixelRounded(point.x - size.width / 2), y: pixelRounded(point.y - size.height / 2),
               width: size.width, height: size.height)
    }

    private func placeAppearancePreview() {
        guard let stage else { return }
        let centre = CGPoint(x: pixelRounded(bounds.midX), y: pixelRounded(bounds.midY + 18))
        stageGroup.showPreview(stage, centredAt: centre, aboveHint: bounds.height - 52)
        hint.text = stageHint
        hint.frame = centred(hint.intrinsicContentSize, at: CGPoint(x: centre.x, y: bounds.height - 30))
    }

    private func updateStage(canvas: CGFloat, editing: Bool) {
        guard stageIsDirty else { return }
        stageIsDirty = false
        let slots = editor.editorSlots
        let appID = editor.editedAppID
        func slotCommand(_ perform: @escaping (Int) -> Void) -> (Int) -> Void {
            { [editor] index in
                guard editor.editedAppID == appID, slots.indices.contains(index),
                      editor.slotIDs.indices.contains(index), editor.slotIDs[index] == slots[index].id else { return }
                perform(index)
            }
        }
        let inputs = MenuEditorStageInputs(
            slots: slots,
            selectedIndex: editor.selectedMenuIndex,
            appearance: editing ? model.appearance.configuration.atMediumSize : model.appearance.configuration,
            mode: .editor,
            allowsEditing: editing,
            editedAppID: appID,
            centre: editor.centre,
            previewScale: MenuEditorModel.previewScale,
            previewCanvasDiameter: canvas,
            drawsAtMenuSize: true,
            backdrop: stage?.backdrop,
            onSelection: editor.menuDidSelect,
            onEdit: slotCommand(editor.requestEdit),
            onSlotDuplicate: slotCommand { [editor] in editor.duplicateSlot(at: $0) },
            onSlotDelete: slotCommand { [editor] in editor.deleteSlot(at: $0) },
            onSlotEmpty: slotCommand(editor.emptySlot),
            onSlotReset: slotCommand(editor.resetSlotToDefault),
            onSlotAllow: slotCommand { [weak model] in model?.allowAccess(forSlotAt: $0) },
            onPresetDrop: { [editor] plugin, index in
                editor.editedAppID == appID && editor.placePreset(pluginID: plugin, at: index)
            },
            onPresetInsert: { [editor] plugin, index in
                editor.editedAppID == appID && editor.insertPreset(pluginID: plugin, at: index)
            },
            onSlotDrop: { [editor] ids, source in
                editor.editedAppID == appID && editor.reorderSlots(ids: ids, selectedID: source)
            },
            onSlotRemove: { [editor] in editor.editedAppID == appID && editor.deleteSlot(at: $0) },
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

    private var ringPreviewSlot: Int? {
        guard model.trigger.alternateActionMode == .alternateRing else { return nil }
        let slots = editor.menuSlots
        let selected = editor.selectedMenuIndex
        if slots.indices.contains(selected), slots[selected].item?.alternateActions.isEmpty == false { return selected }
        return slots.firstIndex { $0.item?.alternateActions.isEmpty == false }
    }

    private var stageHint: String {
        guard page == .menu else {
            if stageGroup.canPan { return localized("Actual size · Drag to see more") }
            if model.trigger.alternateActionMode == .alternateRing, ringPreviewSlot == nil {
                return localized("Add Alternate Actions to a Slot to preview the ring.")
            }
            return localized("Preview in Editor Mode")
        }
        if editor.editedApp != nil {
            return localized("Drag to swap Slots · Drag off the Menu to remove")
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
        let showsWell = page == .menu && editor.menuSlots.count > 1 && phase != nil
        let showsHint = !showsWell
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
        let offset = HostStyle.reduceMotion ? 0 : offset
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
        group.fillMode = .backwards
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
              window?.firstResponder is NSTextView == false, editor.editingMenuIndex == nil,
              slotDragPhase == nil, event.charactersIgnoringModifiers?.lowercased() == "z" else { return false }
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
            menuEditor: editor, installer: model.pluginInstaller, privacy: model.privacy,
            updates: model.pluginUpdates, repositories: model.pluginRepositories,
            hasPluginSettings: { [weak model] in model?.hasPluginSettings($0) ?? false },
            requestedDetails: model.requestedPluginDetails,
            requestedDetailsShown: { [weak model] in model?.pluginDetailsShown() },
            openDetails: { [weak model] in model?.showPluginDetails($0) },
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

struct MenuEditorStageInputs {
    let slots: [EditorMenuSlot]
    let selectedIndex: Int
    let appearance: MenuAppearanceConfiguration
    let mode: RadialMenuPresentationMode
    let allowsEditing: Bool
    var editedAppID: AppBundleIdentifier?
    let centre: MenuEditorCentre
    let previewScale: CGFloat
    let previewCanvasDiameter: CGFloat
    var drawsAtMenuSize = false
    var takesPresetsOnly = false
    var backdrop: MenuEditorStageView.Backdrop?
    let onSelection: (Int) -> Void
    let onEdit: (Int) -> Void
    var onSlotDuplicate: (Int) -> Void = { _ in }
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
        view.updateEditorSlots(slots, appearance: appearance, editedAppID: editedAppID)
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
        nsView.updateEditorSlots(slots, appearance: appearance, editedAppID: editedAppID)
        nsView.showEditorCentre(centre)
        nsView.selectEditorItem(at: selectedIndex)
    }

    private func applyCallbacks(to view: RadialMenuView) {
        view.takesPresetsOnly = takesPresetsOnly
        guard mode == .editor, allowsEditing else {
            view.onEditorSelection = nil
            view.onEditorEditRequested = nil
            view.onEditorSlotDuplicateRequested = nil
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
        view.onEditorSlotDuplicateRequested = onSlotDuplicate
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
