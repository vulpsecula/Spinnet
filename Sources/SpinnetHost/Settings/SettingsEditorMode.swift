import AppKit
import SwiftUI
import SpinnetCore

struct SettingsEditorMode: View {
    @ObservedObject var model: SettingsWindowModel
    @ObservedObject var appearance: MenuAppearanceModel
    @ObservedObject var trigger: MenuTriggerModel
    @ObservedObject var privacy: PrivacyPermissionsModel
    @ObservedObject var menuEditor: MenuEditorModel
    @ObservedObject var pluginRepositories: PluginRepositoryModel
    /// A Slot drag on the Menu, for the remove well under it.
    @State private var slotDragPhase: RadialMenuView.SlotDragPhase?
    @Environment(\.colorScheme) private var colorScheme
    private let menuPreviewScale = MenuEditorModel.previewScale
    private let menuPreviewCanvasDiameter = MenuEditorModel.previewCanvasDiameter

    init(model: SettingsWindowModel) {
        self.model = model
        appearance = model.appearance
        trigger = model.trigger
        privacy = model.privacy
        menuEditor = model.menuEditor
        pluginRepositories = model.pluginRepositories
    }

    var body: some View { editorMode }

    @MainActor static func makeSettingsPage(model: SettingsWindowModel, openURL: @escaping (URL) -> Bool) -> NSView {
        makeSettingsPageHost(appearance: model.appearance, soft: false) {
            SettingsEditorMode(model: model)
        }
    }

    /// The Menu on its stage (#145), placed as the Settings boards place
    /// it: the panel 340 wide at the right, inset 12; the Menu centred in
    /// the room left of it (x 370 and y 356 on the 1036 × 736 stage, y 386
    /// on Appearance, whose Menu has no hint chip above it); its tools on a
    /// palette at the left, centred vertically; a line of hints under it.
    /// The Menu page always draws the Menu at Medium, whatever Menu Size
    /// says; Appearance previews the chosen size.
    private var editorMode: some View {
        let menuSlots = menuEditor.menuSlots
        let isMenuPage = model.page == .menu
        return GeometryReader { proxy in
            let size = proxy.size
            // The Menu page's Plugin Library and the Appearance panel float
            // on the stage at its right; the Menu is centred in what is left.
            let panelWidth = isMenuPage ? MenuEditorView.width : Self.stagePanelWidth
            let panelLeft = size.width - 12 - panelWidth
            let centre = CGPoint(x: ((56 + panelLeft) / 2).rounded(),
                                 y: (size.height / 2 + (isMenuPage ? -12 : 18)).rounded())
            // The Menu page's canvas stops short of the panel, so drags over
            // the panel never reach the Menu.
            let canvas: CGFloat = isMenuPage ? min(600, ((panelLeft - centre.x) * 2 - 8).rounded()) : 760
            // The stage's top-left corner in the Menu canvas.
            let backdrop = MenuEditorStageView.Backdrop(size: size, origin: CGPoint(x: canvas / 2 - centre.x,
                                                                                     y: canvas / 2 - centre.y),
                                                        dark: colorScheme == .dark)
            ZStack(alignment: .topLeading) {
                MenuEditorModeRepresentable(
                    slots: menuEditor.editorSlots,
                    selectedIndex: menuEditor.selectedMenuIndex,
                    appearance: isMenuPage ? appearance.configuration.atMediumSize : appearance.configuration,
                    mode: .editor,
                    allowsEditing: isMenuPage,
                    allowsArrangement: menuEditor.canArrangeSlots,
                    centre: menuEditor.centre,
                    previewScale: menuPreviewScale,
                    previewCanvasDiameter: canvas,
                    drawsAtMenuSize: true,
                    backdrop: backdrop,
                    onSelection: menuEditor.selectMenuItem,
                    onEdit: menuEditor.requestEdit,
                    onSlotDelete: { _ = menuEditor.requestSlotDeletion(at: $0) },
                    onSlotEmpty: menuEditor.emptySlot,
                    onSlotReset: menuEditor.resetSlotToDefault,
                    onPresetDrop: menuEditor.placePreset,
                    onPresetInsert: menuEditor.insertPreset,
                    onSlotDrop: { menuEditor.reorderSlots(ids: $0, selectedID: $1) },
                    onSlotRemove: { menuEditor.removeSlotNow(at: $0) },
                    onSlotDragPhase: { phase in
                        withAnimation(HostMotion.settle.animation) { slotDragPhase = phase }
                    },
                    presetPreview: { menuEditor.presetPreview(pluginID: $0) }
                )
                .id(model.page)
                .frame(width: canvas, height: canvas)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(localized("Editor Mode"))
                .position(centre)

                Text(stageHint)
                    .hostFont(size: 11.5, weight: .medium)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.body)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(StageGlass(stageSize: size, cornerRadius: 12, veil: 0.52, blur: 16, saturation: 1.5))
                    .fixedSize()
                    .position(x: centre.x, y: size.height - 46 + 12.5)
                    .allowsHitTesting(false)
                    .opacity(slotDragPhase == nil && menuEditor.removalNotice == nil ? 1 : 0)

                if isMenuPage, let phase = slotDragPhase {
                    SlotRemoveWell(isHot: phase == .removing, stageSize: size)
                        .position(x: centre.x, y: size.height - 14 - 22)
                        .transition(.offset(y: 30).combined(with: .opacity))
                }

                if isMenuPage, slotDragPhase == nil, let notice = menuEditor.removalNotice {
                    SlotRemovalToast(message: notice.message, undo: menuEditor.undoSlotEdit)
                        .position(x: centre.x, y: size.height - 22 - 18)
                        .transition(.offset(y: 14).combined(with: .opacity))
                        .task(id: notice.id) {
                            try? await Task.sleep(nanoseconds: 3_200_000_000)
                            if menuEditor.removalNotice?.id == notice.id {
                                withAnimation(HostMotion.settle.animation) { menuEditor.dismissRemovalNotice() }
                            }
                        }
                }

                if isMenuPage {
                    VStack(spacing: 2) {
                        appSwitcher
                        Rectangle().fill(SwiftUIHostStyle.Chrome.line(0.14)).frame(width: 22, height: 1).padding(.vertical, 4)
                        paletteButton(.plus, size: 19, label: localized("Add empty Slot"), action: menuEditor.addEmptySlot)
                            .disabled(menuSlots.count >= 12 || !menuEditor.canArrangeSlots)
                        paletteButton(.arrowUUpLeft, size: 18, label: localized("Undo Slot edit"), action: menuEditor.undoSlotEdit)
                            .disabled(!menuEditor.canUndoSlotEdit)
                            .keyboardShortcut("z", modifiers: .command)
                        paletteButton(.arrowUUpRight, size: 18, label: localized("Redo Slot edit"), action: menuEditor.redoSlotEdit)
                            .disabled(!menuEditor.canRedoSlotEdit)
                            .keyboardShortcut("z", modifiers: [.command, .shift])
                    }
                    .padding(6)
                    .frame(width: 48)
                    .background(StageGlass(stageSize: size, cornerRadius: 24, veil: 0.62, blur: 24))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(SwiftUIHostStyle.Chrome.line(0.06), lineWidth: 0.5))
                    .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.16), radius: 13, y: 10)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(localized("Menu tools"))
                    .position(x: 14 + 24, y: size.height / 2)
                }

                // The Plugin Library or the Appearance panel: glass on the
                // stage, the stage blurred through it.
                pageContent
                    .frame(width: panelWidth, height: max(size.height - 24, 0), alignment: .topLeading)
                    .background(StageGlass(stageSize: size, cornerRadius: 20, veil: 0.72))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(SwiftUIHostStyle.Chrome.line(0.08), lineWidth: 0.5))
                    .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.20), radius: 22, y: 18)
                    .padding(.leading, panelLeft)
                    .padding(.top, 12)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .coordinateSpace(name: StageGlass.space)
        }
    }

    /// The width of the panel on the Appearance stage.
    static let stagePanelWidth: CGFloat = 340

    private static func paletteIcon(_ image: NSImage) -> NSImage {
        NSImage(size: NSSize(width: 26, height: 26), flipped: false) { rect in
            image.draw(in: rect)
            return true
        }
    }

    private var stageHint: String {
        guard model.page == .menu else {
            return localized("Preview in Editor Mode · Appearance changes show here at once · Nothing runs")
        }
        if let app = menuEditor.editedApp {
            return localized("Editing \(app.name) · Default Slots follow the default Menu · Right-click a Slot to reset it")
        }
        return localized("Double-click a Slot to edit · Drag it off the Menu to remove · ⌘Z to undo")
    }

    private func paletteButton(_ icon: PhosphorIcon, size: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Phosphor(icon, size: size)
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(SettingsPaletteButtonStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    /// Chooses whether the Menu Editor edits the default Menu or one App's
    /// App Overrides: Default, each App with overrides, and Add App…. The
    /// Hub then shows that App.
    private var appSwitcher: some View {
        VStack(spacing: 6) {
            Menu {
                Button(localized("Default Menu")) { menuEditor.editApp(nil) }
                let apps = menuEditor.switcherApps
                if !apps.isEmpty {
                    Divider()
                    ForEach(apps) { app in
                        Button(app.name) { menuEditor.editApp(app.bundleIdentifier) }
                    }
                }
                Divider()
                Menu(localized("Add App")) {
                    let running = menuEditor.runningAppsToAdd
                    ForEach(running) { app in
                        Button(app.name) {
                            menuEditor.addApp(bundleIdentifier: app.bundleIdentifier.rawValue, name: app.name)
                        }
                    }
                    if !running.isEmpty { Divider() }
                    Button(localized("Choose from Applications…"), action: menuEditor.chooseAppToAdd)
                }
                if let app = menuEditor.editedApp {
                    Divider()
                    Button(localized("Remove \(app.name)…"), action: menuEditor.removeEditedApp)
                        .accessibilityLabel(localized("Remove App \(app.name)"))
                }
            } label: {
                // A menu's label draws an image at its own size, so the
                // icon is resized before it gets there.
                Image(nsImage: Self.paletteIcon(menuEditor.centre.icon ?? NSApp.applicationIconImage))
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
            }
            // A button-style menu draws its label as the view lays it out.
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .modifier(SettingsPaletteHover())
            .disabled(menuEditor.editingMenuIndex != nil)
            .accessibilityLabel(localized("App"))
            .accessibilityValue(menuEditor.editedApp?.name ?? localized("Default"))
            .help(localized("Edit the default Menu, or what one App shows in its Slots"))
        }
    }

    private var pageContent: some View {
        Group {
            switch model.page {
            case .menu:
                VStack(spacing: 0) {
                PluginLibraryPanelRepresentable(inputs: PluginLibraryPanelView.Inputs(
                    editor: model.editor,
                    app: menuEditor.editedAppID,
                    selectedMenuIndex: menuEditor.selectedMenuIndex,
                    placementMessage: menuEditor.placementMessage,
                    libraryPresetsForQuery: menuEditor.libraryPresets(matching:filter:),
                    libraryFilters: menuEditor.libraryFilters,
                    onPresetPlacement: menuEditor.placePreset,
                    onInstallPlugin: menuEditor.choosePluginPackage,
                    pluginSource: model.pluginInstallationSource,
                    onPluginSettings: privacy.showPluginSettings,
                    onRemovePlugin: menuEditor.requestPluginRemoval,
                    refusedPluginsForQuery: menuEditor.libraryRefusedPlugins(matching:),
                    onRemoveRefusedPlugin: menuEditor.requestPluginRemoval,
                    pluginUpdates: model.pluginUpdates,
                    repositories: model.pluginRepositories,
                    tab: model.pluginsPanelTab,
                    selectTab: { model.pluginsPanelTab = $0 }
                ))
                }
                .id(menuEditor.refreshToken)
                .onAppear { privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false) }
            case .appearance:
                AppearanceSettingsPanelRepresentable(appearance: appearance, trigger: trigger)
            default:
                EmptyView()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("\(model.page.title) Page Content"))
    }
}

/// The palette buttons' hover for a control that is not a Button, such as
/// the App switcher's menu: the same well, and the icon rising a little.
private struct SettingsPaletteHover: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(isHovered && isEnabled ? 1.06 : 1)
            .background(Circle().fill(SwiftUIHostStyle.Chrome.well(isHovered && isEnabled ? 0.07 : 0)).frame(width: 40, height: 40))
            .animation(HostMotion.raise.animation, value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// A round tool on the Menu stage's palette: 36 points, a quiet fill under
/// the pointer, faded to 32% while disabled.
struct SettingsPaletteButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(SwiftUIHostStyle.Chrome.body)
            .background(Circle().fill(SwiftUIHostStyle.Chrome.well(configuration.isPressed ? 0.12 : isHovered && isEnabled ? 0.07 : 0)))
            .opacity(isEnabled ? 1 : 0.32)
            .onHover { isHovered = $0 }
    }
}

private struct MenuEditorModeRepresentable: NSViewRepresentable {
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
    /// The stage behind the Menu, which its keys are glass over.
    var backdrop: MenuEditorStageView.Backdrop?
    let onSelection: (Int) -> Void
    let onEdit: (Int) -> Void
    let onSlotDelete: (Int) -> Void
    let onSlotEmpty: (Int) -> Void
    let onSlotReset: (Int) -> Void
    let onPresetDrop: (String, Int) -> Bool
    let onPresetInsert: (String, Int) -> Bool
    let onSlotDrop: ([UUID], UUID) -> Bool
    var onSlotRemove: (Int) -> Bool = { _ in false }
    var onSlotDragPhase: (RadialMenuView.SlotDragPhase?) -> Void = { _ in }
    var presetPreview: (String) -> (title: String, icon: MenuItemIcon)? = { _ in nil }

    func makeNSView(context: Context) -> MenuEditorStageView {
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

    func updateNSView(_ stage: MenuEditorStageView, context: Context) {
        if stage.backdrop != backdrop { stage.backdrop = backdrop }
        let nsView = stage.menuView
        applyCallbacks(to: nsView)
        nsView.updateEditorSlots(slots, appearance: appearance, allowsArrangement: allowsArrangement)
        nsView.showEditorCentre(centre)
        nsView.selectEditorItem(at: selectedIndex)
    }

    private func applyCallbacks(to view: RadialMenuView) {
        guard mode == .editor, allowsEditing else {
            view.onEditorSelection = nil
            view.onEditorEditRequested = nil
            view.onEditorSlotDeleteRequested = nil
            view.onEditorSlotEmptyRequested = nil
            view.onEditorSlotResetRequested = nil
            view.onPresetDrop = nil
            view.onPresetInsert = nil
            view.onSlotDrop = nil
            view.onEditorSlotRemove = nil
            view.onSlotDragPhase = nil
            view.presetPreview = nil
            return
        }
        view.onEditorSelection = onSelection
        view.onEditorEditRequested = onEdit
        view.onEditorSlotDeleteRequested = onSlotDelete
        view.onEditorSlotEmptyRequested = onSlotEmpty
        view.onEditorSlotResetRequested = onSlotReset
        view.onPresetDrop = onPresetDrop
        view.onPresetInsert = onPresetInsert
        view.onSlotDrop = onSlotDrop
        view.onEditorSlotRemove = onSlotRemove
        view.onSlotDragPhase = onSlotDragPhase
        view.presetPreview = presetPreview
    }
}

private struct AppearanceSettingsPanelRepresentable: NSViewRepresentable {
    let appearance: MenuAppearanceModel
    let trigger: MenuTriggerModel
    @Environment(\.hostTextScale) private var textScale

    func makeNSView(context: Context) -> AppearanceSettingsPanelView {
        AppearanceSettingsPanelView(appearance: appearance, trigger: trigger)
    }

    func updateNSView(_ panel: AppearanceSettingsPanelView, context: Context) {
        if panel.hostEnvironment.textScale != textScale {
            panel.updateHostEnvironment { $0.textScale = textScale }
        }
    }
}


private struct PluginLibraryPanelRepresentable: NSViewRepresentable {
    let inputs: PluginLibraryPanelView.Inputs
    @Environment(\.hostTextScale) private var textScale

    func makeNSView(context: Context) -> PluginLibraryPanelView {
        PluginLibraryPanelView(inputs: inputs)
    }

    func updateNSView(_ panel: PluginLibraryPanelView, context: Context) {
        if panel.hostEnvironment.textScale != textScale {
            panel.updateHostEnvironment { $0.textScale = textScale }
        }
        panel.update(inputs)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PluginLibraryPanelView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: MenuEditorView.width, height: 0))
    }
}
