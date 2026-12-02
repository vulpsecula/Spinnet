import AppKit
import SwiftUI
import SpinnetCore

struct SettingsRootView: View {
    @ObservedObject var model: SettingsWindowModel
    /// Observed separately: a nested ObservableObject does not republish
    /// through its owner.
    @ObservedObject var appearance: MenuAppearanceModel
    @ObservedObject var trigger: MenuTriggerModel
    @ObservedObject var clipboardHistory: ClipboardHistorySettingsModel
    @ObservedObject var privacy: PrivacyPermissionsModel
    @ObservedObject var menuEditor: MenuEditorModel
    @ObservedObject var screenshots: ScreenshotSettingsModel
    @ObservedObject var welcomeGuide: WelcomeGuideModel
    @ObservedObject var pluginRepositories: PluginRepositoryModel
    let openURL: (URL) -> Bool

    init(model: SettingsWindowModel, openURL: @escaping (URL) -> Bool) {
        self.model = model
        self.menuEditor = model.menuEditor
        self.appearance = model.appearance
        self.trigger = model.trigger
        self.clipboardHistory = model.clipboardHistory
        self.privacy = model.privacy
        self.screenshots = model.screenshots
        self.welcomeGuide = model.welcomeGuide
        self.pluginRepositories = model.pluginRepositories
        self.openURL = openURL
    }
    @FocusState private var focusedPage: SettingsPage?
    /// A Slot drag on the Menu, for the remove well under it.
    @State private var slotDragPhase: RadialMenuView.SlotDragPhase?
    @Environment(\.colorScheme) private var colorScheme
    private let menuPreviewScale = MenuEditorModel.previewScale
    private let menuPreviewCanvasDiameter = MenuEditorModel.previewCanvasDiameter

    var body: some View {
        if model.isQuitting {
            Color(nsColor: .windowBackgroundColor)
        } else {
            // Text Size reaches every view's text; text that sets no font
            // takes the system's 13 at that size.
            content
                .hostFont(size: 13)
                .environment(\.hostTextScale, CGFloat(appearance.textScale))
        }
    }

    /// The Settings window (#143): the sidebar as an inset card with how
    /// the Menu opens at its foot, and the page's title over its stage.
    private var content: some View {
        // Positions from the Settings boards: the sidebar card inset 8, the
        // page title at x 240 over a stage from x 232, y 52, 12 from the
        // window's right and bottom edges.
        HStack(spacing: 0) {
            navigation
                .frame(width: 204)
                .padding(8)
            VStack(alignment: .leading, spacing: 0) {
                Text(model.page.title)
                    .hostFont(size: 15, weight: .bold)
                    .tracking(-0.15)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.leading, 8)
                    .padding(.top, 16)
                    .frame(height: 52, alignment: .topLeading)
                GeometryReader { stage in
                    HStack(spacing: 0) {
                        if model.page.showsEditorMode {
                            editorMode
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            pageContent
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                    }
                    .environment(\.settingsStage, SettingsStageInfo(size: stage.size, soft: !model.page.showsEditorMode))
                }
                .coordinateSpace(name: StageGlass.space)
                .background(SettingsStage(soft: !model.page.showsEditorMode))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.trailing, 12)
                .padding(.bottom, 12)
            }
            .padding(.leading, 12)
        }
        .overlay(alignment: .bottomLeading) { openMenuPanelLayer }
        .background(SwiftUIHostStyle.Chrome.window)
        .ignoresSafeArea()
        .frame(minWidth: 1_280, maxWidth: .infinity, minHeight: 720, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            focusedPage = model.page
            menuEditor.refreshMenuSlots()
        }
        .onChange(of: model.page) { focusedPage = $0 }
        .sheet(isPresented: Binding(
            get: { privacy.pluginSettingsManifest != nil },
            set: { if !$0 { model.closePluginSettings() } }
        ), onDismiss: model.pluginSettingsDidDismiss) {
            if let manifest = privacy.pluginSettingsManifest {
                PluginConsentSheet(privacy: privacy, manifest: manifest,
                                   onDone: model.finishPluginSettings,
                                   onCancel: model.closePluginSettings,
                                   connections: model.connectionSettingsModel(for: manifest),
                                   requiresConnection: model.connectionSetupRequired,
                                   screenshotSettings: manifest.commands.contains { $0.hostCommand?.captureSource != nil } ? screenshots : nil,
                                   pluginSettings: model.pluginSettingsModel(for: manifest),
                                   pluginStorage: model.pluginStorageModel(for: manifest))
            }
        }
        .sheet(item: Binding(
            get: { menuEditor.pendingInstallation },
            set: { if $0 == nil { menuEditor.cancelPendingInstallation() } }
        )) { installation in
            PluginInstallSheet(installation: installation,
                               onCancel: menuEditor.cancelPendingInstallation,
                               onInstall: menuEditor.confirmPendingInstallation)
        }
        .alert(menuEditor.installationResult?.title ?? "", isPresented: Binding(
            get: { menuEditor.installationResult != nil },
            set: { if !$0 { menuEditor.installationResult = nil } }
        )) {
            Button(localized("OK"), role: .cancel) { menuEditor.installationResult = nil }
        } message: {
            Text(menuEditor.installationResult?.message ?? "")
        }
        .alert(menuEditor.deletionTitle, isPresented: Binding(
            get: { menuEditor.slotPendingDeletion != nil },
            set: { if !$0 { menuEditor.cancelSlotDeletion() } }
        )) {
            Button(localized("Cancel"), role: .cancel, action: menuEditor.cancelSlotDeletion)
            Button(localized("Delete Slot"), role: .destructive, action: menuEditor.confirmSlotDeletion)
        } message: {
            Text(menuEditor.deletionMessage)
        }
        .alert(menuEditor.removalTitle, isPresented: Binding(
            get: { menuEditor.pluginPendingRemoval != nil },
            set: { if !$0 { menuEditor.cancelPluginRemoval() } }
        )) {
            Button(localized("Cancel"), role: .cancel, action: menuEditor.cancelPluginRemoval)
            Button(localized("Remove and Keep Data")) { menuEditor.confirmPluginRemoval(keepingData: true) }
            Button(localized("Remove and Delete Data"), role: .destructive) { menuEditor.confirmPluginRemoval(keepingData: false) }
        } message: {
            Text(menuEditor.removalMessage)
        }
        .alert(
            localized("Replace Menu Item in Slot \((menuEditor.presetPendingReplacement?.slotIndex ?? 0) + 1)?"),
            isPresented: presetReplacementAlertBinding
        ) {
            Button(localized("Cancel"), role: .cancel, action: menuEditor.cancelPresetReplacement)
            Button(localized("Replace"), role: .destructive, action: menuEditor.confirmPresetReplacement)
                .keyboardShortcut(.defaultAction)
        } message: {
            Text(menuEditor.replacementMessage)
        }
        .sheet(isPresented: Binding(
            get: { welcomeGuide.isPresented },
            // Closing the sheet any other way counts as skipping it; a quit
            // takes it down without closing it.
            set: { if !$0, welcomeGuide.isPresented, !model.isQuitting { welcomeGuide.skip() } }
        )) {
            WelcomeGuideSheet(guide: welcomeGuide, officialPlugins: model.officialPlugins, privacy: privacy, openURL: openURL,
                              triggerControls: menuTriggerSettings,
                              offersStarterMenu: { model.offersStarterMenu }, continueGuide: model.continueWelcomeGuide)
        }
        .overlay(alignment: .topTrailing) {
            if privacy.permissionGuidePresented, !welcomeGuide.isPresented {
                PermissionGuideBanner(
                    openSettings: openAccessibilitySettings,
                    dismiss: privacy.dismissPermissionGuide
                )
                .padding(16)
            }
        }
    }

    /// The Open Menu panel, as its board places it: over the stage, 12
    /// points right of the sidebar and 8 above the window's bottom edge,
    /// growing out of the sidebar's foot. A click elsewhere or Esc closes it.
    @ViewBuilder private var openMenuPanelLayer: some View {
        if model.isOpenMenuPanelOpen {
            GeometryReader { window in
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { closeTriggerPanel() }
                    .accessibilityHidden(true)
                OpenMenuPanel(trigger: trigger, privacy: privacy, onMouseCaptureChanged: model.onMouseCaptureChanged,
                              openAccessibilitySettings: openAccessibilitySettings,
                              onPointerLeft: {
                                  // Leaving closes it briskly; the panel is not
                                  // what the pointer went for.
                                  withAnimation(HostMotion.settle.animation) { model.isOpenMenuPanelOpen = false }
                              })
                    .background {
                        // The board's glass: what is behind, blurred, under a
                        // near-white veil. The stage is what shows through.
                        StageGlass(stageSize: CGSize(width: max(window.size.width - 244, 1),
                                                     height: max(window.size.height - 64, 1)),
                                   space: "settings-window", stageOrigin: CGPoint(x: 232, y: 52),
                                   cornerRadius: 22, veil: 0.86, blur: 30, soft: !model.page.showsEditorMode)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(SwiftUIHostStyle.Chrome.line(0.12), lineWidth: 0.5))
                    .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.24), radius: 25, y: 18)
                    .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.08), radius: 3, y: 2)
                    .padding(.leading, 224)
                    .padding(.bottom, 8)
                    .onExitCommand { closeTriggerPanel() }
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.94, anchor: .bottomLeading).combined(with: .opacity),
                        removal: .scale(scale: 0.97, anchor: .bottomLeading).combined(with: .opacity)))
            }
            }
            .coordinateSpace(name: "settings-window")
        }
    }

    private func closeTriggerPanel() {
        withAnimation(HostMotion.openClose.animation) { model.isOpenMenuPanelOpen = false }
    }

    private var presetReplacementAlertBinding: Binding<Bool> {
        Binding(
            get: { menuEditor.presetPendingReplacement != nil },
            set: { if !$0 { menuEditor.cancelPresetReplacement() } }
        )
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The window's buttons sit above the title (InsetWindowButtons).
            Text("Spinnet")
                .hostFont(size: 17, weight: .bold)
                .tracking(-0.25)
                .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                .frame(height: 26)
                .padding(.leading, 20)
                .padding(.top, 46)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 2) {
                ForEach(SettingsPage.allCases, id: \.self) { page in
                    navigationButton(page)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 12)

            Spacer()
            SettingsTriggerStatusBar(trigger: trigger, privacy: privacy, isPanelOpen: Binding(
                get: { model.isOpenMenuPanelOpen },
                set: { open in withAnimation(HostMotion.openClose.animation) { model.isOpenMenuPanelOpen = open } }
            ))
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        // The foot's open state fills to the card's rounded corners.
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .background {
            // The boards' sidebar card: a cool grey gradient, a white top
            // highlight, a hairline ring and a soft shadow.
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [SwiftUIHostStyle.Chrome.sidebarTop, SwiftUIHostStyle.Chrome.sidebarBottom],
                                     startPoint: .top, endPoint: .bottom))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [SwiftUIHostStyle.Chrome.highlight, .clear],
                                                     startPoint: .top, endPoint: .init(x: 0.5, y: 0.02)), lineWidth: 1)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(HostStyle.increaseContrast ? Color.primary.opacity(0.4) : SwiftUIHostStyle.Chrome.line(0.10),
                                      lineWidth: 0.5)
                }
                .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.08), radius: 9, y: 6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("Settings Navigation"))
    }

    private func navigationButton(_ page: SettingsPage) -> some View {
        Button {
            model.selectPage(page)
            if model.page == page {
                focusedPage = page
            }
        } label: {
            Label { Text(page.title).lineLimit(1).minimumScaleFactor(0.75) } icon: { Phosphor(page.phosphorIcon, size: 17) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(SettingsNavigationButtonStyle(isSelected: page == model.page))
        .modifier(NoFocusRing())
        .accessibilityLabel(page.title)
        .accessibilityIdentifier(page.accessibilityIdentifier.rawValue)
        .accessibilityHint(localized("Show \(page.title) settings."))
        .accessibilityValue(page == model.page ? localized("Selected") : localized("Not selected"))
        .focused($focusedPage, equals: page)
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

    /// The Welcome Guide's Menu Trigger step: the Open Menu panel itself
    /// (#144), on a card.
    private var menuTriggerSettings: some View {
        OpenMenuPanel(trigger: trigger, privacy: privacy, onMouseCaptureChanged: model.onMouseCaptureChanged,
                      openAccessibilitySettings: openAccessibilitySettings)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(SwiftUIHostStyle.Chrome.glass(1)))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(SwiftUIHostStyle.Chrome.line(0.08), lineWidth: 0.5))
            .frame(maxWidth: .infinity)
    }

    private func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        _ = openURL(url)
    }

    private var pageContent: some View {
        Group {
            switch model.page {
            case .general:
                GeneralSettingsView(model: model, launchAtLogin: model.launchAtLogin, pluginUpdates: model.pluginUpdates,
                                    interfaceLanguage: model.interfaceLanguage)
            case .menu:
                VStack(spacing: 0) {
                MenuEditorView(
                    editor: model.editor,
                    app: menuEditor.editedAppID,
                    selectedMenuIndex: $menuEditor.selectedMenuIndex,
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
                    tab: $model.pluginsPanelTab
                )
                }
                .id(menuEditor.refreshToken)
                .onAppear { privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false) }
            case .appearance:
                AppearanceSettingsView(
                    alternateActionMode: $trigger.alternateActionMode,
                    theme: $appearance.theme,
                    menuSize: $appearance.menuSize,
                    menuItemNames: $appearance.menuItemNames,
                    font: $appearance.font,
                    fontWeight: $appearance.fontWeight,
                    fontSize: $appearance.fontSize,
                    textScale: $appearance.textScale,
                    reducesMotion: $appearance.reducesMotion,
                    beginMenuSizeAdjustment: appearance.beginMenuSizeAdjustment,
                    endMenuSizeAdjustment: appearance.endMenuSizeAdjustment,
                    canUndo: appearance.canUndo,
                    canRedo: appearance.canRedo,
                    undo: appearance.undo,
                    redo: appearance.redo,
                    reset: appearance.reset
                )
            case .privacyAndPermissions:
                PrivacySettingsView(
                    pluginData: model.pluginData,
                    privacy: privacy,
                    clipboardCollectionEnabled: $clipboardHistory.collectionEnabled,
                    clipboardCollectionPaused: $clipboardHistory.collectionPaused,
                    clipboardRetention: $clipboardHistory.retention,
                    clipboardCollectionStatus: clipboardHistory.status,
                    clearHistory: { clipboardHistory.clear() },
                    turnOffHistory: clipboardHistory.turnOff,
                    excludedApplications: clipboardHistory.excludedApplications,
                    addExcludedApplication: clipboardHistory.addExcludedApplication,
                    removeExcludedApplication: clipboardHistory.removeExcludedApplication,
                    exclusionsFocus: clipboardHistory.exclusionsFocus,
                    openURL: openURL,
                    backgroundOperationsStatus: privacy.backgroundOperationsStatus,
                    backgroundOperationsError: privacy.backgroundOperationsError,
                    backgroundOperationsEnabling: privacy.backgroundOperationsEnabling,
                    manageBackgroundOperations: privacy.manageBackgroundOperations
                )
                .onAppear {
                    privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false)
                    privacy.refreshBackgroundOperationsStatusAsynchronously()
                }
            case .about:
                AboutSettingsView(metadata: model.metadata, activation: model.activation, releases: model.spinnetReleases,
                                  openURL: openURL)
            }
        }
        // Every page lays out its own insets, as its board does.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("\(model.page.title) Page Content"))
        .sheet(isPresented: editingSheetBinding) {
            if let index = menuEditor.editingMenuIndex {
                SlotConfigurationSheet(
                    editor: model.editor,
                    app: menuEditor.editedAppID,
                    slotIndex: index,
                    presetPluginID: menuEditor.pendingPresetSetup?.pluginID,
                    permissionModel: privacy,
                    onSaved: model.saveMenuItem,
                    credentialStore: model.credentialStore,
                    pluginSettings: { [store = model.pluginSettingsStore] manifest in
                        manifest.resolvedSettings(stored: store?.values(for: manifest.id) ?? [:])
                    },
                    pluginSettingsSheet: { [model, privacy, screenshots] manifest, done in
                        AnyView(PluginConsentSheet(
                            privacy: privacy, manifest: manifest,
                            onDone: { model.closePluginSettings(); done() },
                            onCancel: { model.closePluginSettings(); done() },
                            connections: model.connectionSettingsModel(for: manifest),
                            screenshotSettings: manifest.commands.contains { $0.hostCommand?.captureSource != nil } ? screenshots : nil,
                            pluginSettings: model.pluginSettingsModel(for: manifest),
                            pluginStorage: model.pluginStorageModel(for: manifest)))
                    }
                )
            }
        }
    }

    private var editingSheetBinding: Binding<Bool> {
        Binding(
            get: { menuEditor.editingMenuIndex != nil },
            set: {
                guard !$0 else { return }
                if menuEditor.pendingPresetSetup != nil {
                    menuEditor.cancelPresetSetup()
                } else {
                    menuEditor.editingMenuIndex = nil
                }
            }
        )
    }
}

private struct SettingsNavigationButtonStyle: ButtonStyle {
    let isSelected: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .hostFont(size: 13, weight: isSelected ? .semibold : .medium)
            .foregroundStyle(isSelected ? Color.white : SwiftUIHostStyle.Chrome.label)
            .labelStyle(SettingsNavigationLabelStyle(isSelected: isSelected))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background {
                // Selected: the accent, lighter at the top, with a top
                // highlight and a soft accent shadow, as on the boards.
                if isSelected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(SwiftUIHostStyle.accentGradient)
                        .overlay(alignment: .top) {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .clear],
                                                             startPoint: .top, endPoint: .init(x: 0.5, y: 0.12)),
                                              lineWidth: 1)
                        }
                        .shadow(color: SwiftUIHostStyle.accentShadow.opacity(0.26), radius: 3, y: 2)
                } else {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(SwiftUIHostStyle.Chrome.well(configuration.isPressed ? 0.10 : isHovered ? 0.05 : 0))
                }
            }
            .onHover { isHovered = $0 }
            .animation(HostMotion.settle.animation, value: isSelected)
    }
}

private struct SettingsNavigationLabelStyle: LabelStyle {
    let isSelected: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.icon
                .hostFont(size: 15)
                .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                .frame(width: 17, height: 17)
            configuration.title
                .foregroundStyle(isSelected ? Color.white : SwiftUIHostStyle.Chrome.label)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }
}

/// The selected row already shows where the keyboard is; the boards draw
/// no focus ring on top of it.
private struct NoFocusRing: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) { content.focusEffectDisabled() } else { content }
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
