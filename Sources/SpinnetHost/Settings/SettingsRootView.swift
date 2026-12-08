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
                            SettingsEditorMode(model: model)
                                .modifier(editingSheetModifier)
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
            case .menu, .appearance:
                EmptyView()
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
        .modifier(editingSheetModifier)
    }

    private var editingSheetModifier: some ViewModifier {
        SettingsReferenceEditingSheet(model: model)
    }
}

private struct SettingsReferenceEditingSheet: ViewModifier {
    @ObservedObject var model: SettingsWindowModel
    @ObservedObject var menuEditor: MenuEditorModel
    @ObservedObject var privacy: PrivacyPermissionsModel
    @ObservedObject var screenshots: ScreenshotSettingsModel

    init(model: SettingsWindowModel) {
        self.model = model
        menuEditor = model.menuEditor
        privacy = model.privacy
        screenshots = model.screenshots
    }

    func body(content: Content) -> some View {
        content.sheet(isPresented: editingSheetBinding) {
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

struct SettingsNavigationButtonStyle: ButtonStyle {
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
