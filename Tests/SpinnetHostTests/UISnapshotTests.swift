import AppKit
@testable import SpinnetCore
import SpinnetTestSupport
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

/// Before/after images for the Host UI rebuild (#115). Runs only with
/// `SPINNET_UI_SNAPSHOT_DIR` set, and writes one PNG per surface, appearance
/// and, for the Menu, Menu Size. The images are for people to compare: they
/// assert nothing about pixels, so restyling never fails this suite.
@MainActor
final class UISnapshotTests: XCTestCase {
    private var directory: URL!
    private var originalAppearance: NSAppearance?
    private var wasHeadless = HostScreenPresence.isHeadless
    private let launchLocale = HostLocalization.locale

    override func setUp() async throws {
        guard let path = ProcessInfo.processInfo.environment["SPINNET_UI_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set SPINNET_UI_SNAPSHOT_DIR to write the #115 snapshots")
        }
        directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        _ = NSApplication.shared
        originalAppearance = NSApp.appearance
        // SPINNET_UI_LANGUAGE=zh-Hans draws the surfaces in Simplified Chinese.
        if let language = ProcessInfo.processInfo.environment["SPINNET_UI_LANGUAGE"] {
            HostLocalization.locale = Locale(identifier: language)
        }
        // The flowing stage at time zero is the boards' stage.
        FlowingStageLayerView.isFrozen = true
        // Spinnet's own Reduce Motion: drawings that loop (the Open Menu
        // gestures) show their still moment, so two runs draw the same.
        UserDefaults.standard.set(true, forKey: HostStyle.reduceMotionDefaultsKey)
        // Captured from the window server, a window must be drawn.
        if Self.capturesOnScreen { HostScreenPresence.isHeadless = false }
        if Self.dumpsAccessibility {
            // SwiftUI builds its accessibility elements only once an
            // assistive app has asked for them; this is that request.
            let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
            for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
                _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
            }
        }
    }

    override func tearDown() async throws {
        // The Settings controllers save Text Size to the standard defaults.
        UserDefaults.standard.removeObject(forKey: HostTextScale.defaultsKey)
        UserDefaults.standard.removeObject(forKey: HostStyle.reduceMotionDefaultsKey)
        FlowingStageLayerView.isFrozen = false
        HostScreenPresence.isHeadless = wasHeadless
        HostLocalization.locale = launchLocale
        NSApp?.appearance = originalAppearance
    }

    private static let appearances: [(name: String, appearance: NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]

    private func eachAppearance(_ body: (String) throws -> Void) rethrows {
        for (name, appearance) in Self.appearances {
            NSApp.appearance = NSAppearance(named: appearance)
            try body(name)
        }
    }

    private func write(_ view: NSView, _ name: String) throws {
        view.layoutSubtreeIfNeeded()
        // Long enough for the Host's springs to settle.
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        view.layoutSubtreeIfNeeded()
        if Self.dumpsAccessibility {
            try accessibilityDump(of: view).write(to: directory.appendingPathComponent("\(name).ax.txt"),
                                                       atomically: true, encoding: .utf8)
        }
        // A window on screen is captured as the window server draws it, with
        // its glass and blur; `cacheDisplay` draws neither.
        if let window = view.window, view === window.contentView, Self.capturesOnScreen,
           let image = try? captureOnScreen(window) {
            try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                .write(to: directory.appendingPathComponent("\(name).png"))
            return
        }
        let bitmap = try render(view)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            .write(to: directory.appendingPathComponent("\(name).png"))
    }

    /// The Settings-Menus and Settings-App-List boards: the rows of a menu's
    /// second level, which AppKit draws only while a menu is open, and the
    /// App list for each place that opens it.
    func testMenuRowsAndAppLists() throws {
        func badge(_ symbol: String) -> MenuItemIcon { MenuItemIcon(symbolName: symbol) }
        let app = { (name: String) in ListedApp(at: URL(fileURLWithPath: "/System/Applications/\(name).app")) }
        let catalog = AppCatalog(defaults: UserDefaults(suiteName: UUID().uuidString)!, running: { ["Calendar", "Mail", "Notes"].map(app) },
                                 installed: { ["Books", "Calculator", "Dictionary", "Maps", "Music", "Photos", "Reminders"].map(app) },
                                 runInBackground: { $0() }, deliver: { $0() })
        catalog.refresh {}
        func list(_ height: CGFloat, search: String = "", _ content: AppListContent) -> AppListView {
            let model = AppListModel(catalog: catalog) { content }
            model.search(search)
            let view = AppListView(model: model, listHeight: height)
            view.search.field.stringValue = search
            return view
        }
        try eachAppearance { name in
            let rows: [HostMenuRow.Content] = [
                .init(icon: badge("character.bubble"), title: "Translator", news: "2.2.0", trailing: .text("10:24")),
                .init(icon: badge("mug"), title: "Homebrew", news: "2.7.0, asks for more access",
                      dot: HostStyle.Status.needsAttention, trailing: .text("10:24")),
                .init(icon: badge("camera"), title: "Shottr", news: "Update check failed", dot: HostStyle.Status.failed,
                      trailing: .button(title: "Retry", label: "Retry", action: {})),
                .init(icon: badge("mug"), title: "redis", news: "Running", dot: HostStyle.Status.done,
                      trailing: .button(title: "Stop", label: "Stop redis", action: {}), opensOnClick: false),
                .init(icon: badge("mug"), title: "postgresql@16", news: "Run by the system", dot: HostStyle.Chrome.tertiary, trailing: .lock)
            ]
            let views = rows.map(HostMenuRow.init)
            views[1].isHighlighted = true
            let lists = [
                list(288, .init(leading: [.init(title: nil, items: [.init(app: .init(name: "Default Menu", bundleID: "default", url: nil), icon: NSApp.applicationIconImage)]),
                                          .init(title: "Have their own Menu", items: [.init(app: app("Mail"), detail: "3 Slots", mark: .chosen),
                                                                                      .init(app: app("Notes"), detail: "1 Slot")])],
                                removal: .init(title: "Remove Mail’s Menu", perform: {}))),
                list(208, .init(leading: [.init(title: "Never collected from", items: [.init(app: app("Passwords"), detail: "Always", mark: .locked),
                                                                                       .init(app: app("Notes"), mark: .chosen)])])),
                list(208, search: "figmo", .init())
            ]
            let height = lists.map(\.intrinsicContentSize.height).max()!
            let host = FlippedSnapshotView(frame: NSRect(x: 0, y: 0, width: 320 + 276 * 3, height: height + 40))
            for (index, view) in views.enumerated() {
                view.frame = NSRect(x: 20, y: 20 + CGFloat(index) * HostMenuRow.height, width: 280, height: HostMenuRow.height)
                host.addSubview(view)
            }
            for (index, view) in lists.enumerated() {
                view.frame = NSRect(origin: NSPoint(x: 320 + CGFloat(index) * 276, y: 20), size: view.intrinsicContentSize)
                host.addSubview(view)
            }
            try writeInWindow(host, "menus-and-app-lists-\(name)")
        }
    }

    /// Puts a view that has no window of its own in one, on the window
    /// background, and writes it.
    private func writeInWindow(_ view: NSView, _ name: String) throws {
        let window = HostWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        // Drawn by the window server, but beyond the screens.
        if Self.capturesOnScreen { window.setFrameOrigin(NSPoint(x: -6000, y: 0)) }
        view.wantsLayer = true
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        }
        defer { window.close() }
        try write(view, name)
    }

    /// Draws a window at the size its controller opens it at. With no screen
    /// (Codex's sandbox) a shown window is held at its minimum height; ordered
    /// out, it takes any size.
    private func restore(_ window: NSWindow, contentSize: NSSize) {
        window.orderOut(nil)
        window.setContentSize(contentSize)
    }

    /// Set `SPINNET_UI_SNAPSHOT_ONSCREEN=1` to show each window and capture
    /// it from the window server (a process may capture its own windows).
    private static var capturesOnScreen: Bool {
        ProcessInfo.processInfo.environment["SPINNET_UI_SNAPSHOT_ONSCREEN"] == "1"
    }

    /// Set `SPINNET_UI_SNAPSHOT_AX=1` to write, beside each image, what
    /// VoiceOver finds there (`<name>.ax.txt`): one line per element that is
    /// more than a plain group, in reading order, with its role, label,
    /// title, value, help, whether it is disabled, its custom actions and
    /// its frame (`@x,y,width,height` in points from the top-left corner).
    /// Scroll bars and the standard actions, which follow from the role, are
    /// left out. The list is flat, so the same elements grouped differently
    /// still read the same; before and after a UI rewrite the two files
    /// should name the same things.
    /// Set `SPINNET_UI_SNAPSHOT_TEXT_SCALE` (for example `1.5`) to draw the
    /// Settings boards at that Text Size; they are drawn at 100% otherwise.
    private static var textScale: Double {
        Double(ProcessInfo.processInfo.environment["SPINNET_UI_SNAPSHOT_TEXT_SCALE"] ?? "") ?? 1
    }

    private static var dumpsAccessibility: Bool {
        ProcessInfo.processInfo.environment["SPINNET_UI_SNAPSHOT_AX"] == "1"
    }

    private func captureOnScreen(_ window: NSWindow) throws -> CGImage {
        window.orderFrontRegardless()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let captured = try XCTUnwrap(CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber),
                                                             [.boundsIgnoreFraming, .bestResolution]))
        // The window server hands back the display's colour space (P3);
        // the boards are sRGB, so convert before anything compares them.
        let srgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: captured.width, height: captured.height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: srgb,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(captured, in: CGRect(x: 0, y: 0, width: captured.width, height: captured.height))
        return try XCTUnwrap(context.makeImage())
    }

    // MARK: - Settings

    /// The Settings boards' Menu, built from the Plugin packages installed
    /// for this user: Slots 1–8 hold Screenshot, Clipboard History, Window
    /// Position, Spotify, Keep Awake, Translator, Homebrew and System
    /// Monitor, and Smart Jump is installed but not in the Menu.
    private func makeBoardController() throws -> SettingsWindowController {
        // A SpinnetPlugins checkout beside this repository first (its icons
        // are the ones the boards draw), then the installed packages.
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folders = [
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("SpinnetPlugins/Plugins"),
            home.appendingPathComponent("Library/Application Support/Spinnet Dev/Plugins", isDirectory: true)
        ]
        var packages: [String: PluginPackage] = [:]
        for folder in folders {
            for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            where url.pathExtension == "spinnetplugin" {
                if let package = try? PluginManifestLoader.load(packageAt: url), packages[package.manifest.id.rawValue] == nil {
                    packages[package.manifest.id.rawValue] = package
                }
            }
        }
        let order = ["com.spinnet.builtin.screenshot", "com.spinnet.clipboard-history", "com.spinnet.window-position",
                     "com.spinnet.external.spotify", "com.spinnet.coffee", "com.spinnet.translator", "com.spinnet.homebrew",
                     "com.spinnet.system-monitor", "com.spinnet.smart-jump"]
        guard order.allSatisfy({ packages[$0] != nil }) else { throw XCTSkip("The board's Plugins are not installed") }
        let registry = PluginRegistry()
        for id in order { try registry.register(try XCTUnwrap(packages[id])) }
        let editor = HostConfigurationEditor(registry: registry, configuration: try HostConfiguration(
            actions: [], menu: MenuConfiguration(slots: Array(repeating: .empty, count: 8))))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "UISnapshotTests.board.\(UUID())"))
        let activationStore = RecordedActivationStore()
        let snapshotDate = Date(timeIntervalSince1970: 1_796_000_000)
        activationStore.setTrialStart(snapshotDate.addingTimeInterval(-7 * 86_400))
        let activation = ActivationModel(isOfficialBuild: true, store: activationStore, defaults: defaults,
                                         purchaseURL: URL(string: "https://example.com/buy"), now: { snapshotDate })
        let controller = SettingsWindowController(editor: editor, defaults: defaults, activation: activation)
        controller.model.trigger.isEnabled = true
        controller.model.trigger.mouseButton = 4
        controller.model.trigger.keyboardShortcut = MenuKeyboardShortcut(manualText: "⌃⌥Space")
        controller.model.trigger.trackpadTrigger = .threeFingers
        controller.model.trigger.mouseClickDragEnabled = true
        controller.model.trigger.trackpadClickDragEnabled = true
        controller.model.trigger.mouseOpeningDelay = 0.2
        controller.model.trigger.trackpadOpeningDelay = 0.25
        controller.model.appearance.menuItemNames = MenuAppearanceConfiguration.MenuItemNames.iconAndName.rawValue
        controller.model.showsStatusItem = true
        controller.model.endedTaskRetention = .oneDay
        let spinnetUpdates = controller.model.spinnetUpdates, updater = RecordedSpinnetUpdater()
        spinnetUpdates.runningVersion = "1.0.0"
        spinnetUpdates.start(updater, runningBuild: "1")
        updater.onEvent(.upToDate)
        // The Menu follows its own theme, not the window's: match the window.
        // Start from System so the board always shows an undoable theme change.
        controller.model.appearance.theme = MenuAppearanceConfiguration.Theme.system.rawValue
        controller.model.appearance.theme = (NSApp.appearance?.isDark == true ? MenuAppearanceConfiguration.Theme.dark
                                              : MenuAppearanceConfiguration.Theme.light).rawValue
        controller.model.appearance.menuSize = MenuAppearanceConfiguration.Size.medium.rawValue
        controller.model.appearance.textScale = Self.textScale
        // Spotify asks to connect first, which a snapshot cannot answer.
        for (index, id) in order.prefix(8).enumerated() where id != "com.spinnet.external.spotify" {
            _ = controller.model.menuEditor.placePreset(pluginID: id, at: index)
            // A Preset that needs setup opens its sheet; leave it unset.
            if controller.model.menuEditor.editingMenuIndex != nil { controller.model.menuEditor.cancelPresetSetup() }
        }
        let homebrew = try XCTUnwrap(packages["com.spinnet.homebrew"])
        let installed = homebrew.manifest
        let next = try PluginManifest(id: installed.id, name: installed.name, version: "9.0.0", commands: [CommandDeclaration(id: CommandID("snapshot"), title: "Open", hostServiceID: "open.url")],
                                      updateSource: installed.updateSource)
        let update = PluginUpdateOffer(tag: "v9.0.0", manifest: next,
                                       review: PluginInstallationReview(manifest: next, requestedAccess: []),
                                       packageURL: homebrew.rootURL)
        let updates = controller.model.pluginUpdates
        updates.runInBackground = { _, work in work() }
        updates.deliver = { $0() }
        updates.checkPluginUpdates = { _, _ in
            let check = PluginUpdateCheck(pluginID: installed.id, installedVersion: installed.version, update: update, refusals: [])
            return PluginUpdateRun(results: [(installed.id, .success(check))], stoppedBy: nil, cancelled: false)
        }
        updates.checkNow()
        controller.model.menuEditor.selectMenuItem(at: 0)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        return controller
    }

    func testSettingsBoardMenu() throws {
        XCTAssertNotNil(StageVideo.poster(dark: false))
        XCTAssertNotNil(StageVideo.poster(dark: true))
        try eachAppearance { appearance in
            let controller = try makeBoardController()
            defer { controller.close() }
            let view = try XCTUnwrap(controller.window?.contentView)
            controller.select(page: .menu)
            try write(view, "board-settings-menu-\(appearance)")
            @MainActor func libraryCard(in content: NSView) -> PluginLibraryRowView? {
                if let card = content as? PluginLibraryRowView, card.preset.pluginID.rawValue == "com.spinnet.smart-jump" {
                    return card
                }
                return content.subviews.lazy.compactMap { libraryCard(in: $0) }.first
            }
            if let window = controller.window, let card = libraryCard(in: view) {
                let point = window.convertPoint(toScreen: NSPoint(x: 520, y: 555))
                card.beginGhost(in: window, at: point, followsPointer: false)
                if let ghost = MenuDragGhost.current {
                    try write(view, "board-settings-menu-library-drag-\(appearance)")
                    ghost.cancel()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.45))
                }
            }
            // A Slot held over the remove well, which grows by 8% under it.
            @MainActor func editorPage(in content: NSView) -> SettingsEditorModeView? {
                (content as? SettingsEditorModeView) ?? content.subviews.lazy.compactMap { editorPage(in: $0) }.first
            }
            if let menu = editorPage(in: view)?.stage?.menuView {
                menu.onSlotDragPhase?(.moving)
                RunLoop.main.run(until: Date().addingTimeInterval(0.4))
                menu.onSlotDragPhase?(.removing)
                try write(view, "board-settings-menu-remove-well-\(appearance)")
                menu.onSlotDragPhase?(nil)
                RunLoop.main.run(until: Date().addingTimeInterval(0.45))
            }
            let sheet = SlotConfigurationSheetViewController(editor: controller.model.editor, slotIndex: 0,
                                                              onSaved: { _ in }, onOpenPluginSettings: { _ in })
            let sheetWindow = HostWindow(contentRect: sheet.view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
            sheetWindow.isReleasedWhenClosed = false
            sheetWindow.appearance = NSApp.appearance
            sheetWindow.contentViewController = sheet
            defer { sheetWindow.close() }
            sheet.view.wantsLayer = true
            sheet.view.effectiveAppearance.performAsCurrentDrawingAppearance {
                sheet.view.layer?.backgroundColor = HostStyle.Chrome.window.cgColor
            }
            try write(sheet.view, "board-settings-menu-configuration-\(appearance)")
            // Safari's App Overrides: Default Slots and an emptied one.
            if ProcessInfo.processInfo.environment["SPINNET_UI_SNAPSHOT_OVERRIDE"] == "1" {
                let editor = controller.model.menuEditor
                _ = editor.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
                editor.editApp(AppBundleIdentifier(rawValue: "com.apple.Safari"))
                editor.emptySlot(at: 2)
                for index in [0, 2] {
                    editor.selectMenuItem(at: index)
                    try write(view, "board-settings-menu-override-slot\(index)-\(appearance)")
                }
                editor.editApp(nil)
                editor.selectMenuItem(at: 0)
            }
            // Two moments of the flowing stage, five seconds apart.
            if ProcessInfo.processInfo.environment["SPINNET_UI_SNAPSHOT_FLOW"] == "1" {
                FlowingStageLayerView.isFrozen = false
                let flowing = try makeBoardController()
                let flowingView = try XCTUnwrap(flowing.window?.contentView)
                flowing.select(page: .menu)
                try write(flowingView, "board-settings-menu-flow-a-\(appearance)")
                RunLoop.main.run(until: Date().addingTimeInterval(5))
                try write(flowingView, "board-settings-menu-flow-b-\(appearance)")
                flowing.close()
                FlowingStageLayerView.isFrozen = true
            }
            if ProcessInfo.processInfo.environment["SPINNET_UI_SNAPSHOT_SLOTS"] == "1" {
                for index in 0..<8 {
                    controller.model.menuEditor.selectMenuItem(at: index)
                    try write(view, "board-settings-menu-slot\(index)-\(appearance)")
                }
                controller.model.menuEditor.selectMenuItem(at: 0)
            }
            // Drags on the Menu: a Slot moving, dragged off to remove, and
            // a Library Preset opening a new Slot or replacing one.
            if ProcessInfo.processInfo.environment["SPINNET_UI_SNAPSHOT_DRAG"] == "1", let window = controller.window {
                func find<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
                    if let match = view as? V { return match }
                    for subview in view.subviews { if let match = find(type, in: subview) { return match } }
                    return nil
                }
                let menu = try XCTUnwrap(find(RadialMenuView.self, in: view))
                let slots = menu.editorSlots
                let centre = NSPoint(x: menu.bounds.midX, y: menu.bounds.midY)
                func screen(_ point: NSPoint) -> NSPoint { window.convertPoint(toScreen: menu.convert(point, to: nil)) }
                func ring(_ degrees: CGFloat, _ radius: CGFloat) -> NSPoint {
                    NSPoint(x: centre.x + sin(degrees * .pi / 180) * radius, y: centre.y + cos(degrees * .pi / 180) * radius)
                }
                let radius = menu.geometryLayout.itemCenterRadius
                let moved = slots[2].presentation
                MenuDragGhost.begin(in: window, icon: MenuDragGhost.iconImage(moved.item?.icon, appearance: window.effectiveAppearance),
                                    title: moved.title, at: screen(ring(180 + 12, radius)))
                XCTAssertTrue(menu.previewSlotMove(id: slots[2].id, to: 4))
                menu.onSlotDragPhase?(.moving)
                menu.slotDragMoved(toScreen: screen(ring(180 + 12, radius)))
                try write(view, "board-settings-menu-drag-move-\(appearance)")
                let off = screen(ring(160, menu.geometryLayout.outerRadius + 70))
                menu.slotDragMoved(toScreen: off)
                try write(view, "board-settings-menu-drag-remove-\(appearance)")
                menu.cancelSlotMovePreview()
                menu.onSlotDragPhase?(nil)
                MenuDragGhost.current?.cancel()
                RunLoop.main.run(until: Date().addingTimeInterval(0.6))

                let board = NSPasteboard(name: .init(UUID().uuidString))
                defer { board.releaseGlobally() }
                board.setString("com.spinnet.smart-jump", forType: RadialMenuView.libraryPresetPasteboardType)
                let preview = controller.model.menuEditor.presetPreview(pluginID: "com.spinnet.smart-jump")
                let between = ring(26, radius)
                MenuDragGhost.begin(in: window, icon: MenuDragGhost.iconImage(preview?.icon, appearance: window.effectiveAppearance),
                                    title: preview?.title ?? "", at: screen(between))
                let sender = SlotDraggingInfo(source: menu, pasteboard: board, location: menu.convert(between, to: nil))
                _ = menu.draggingEntered(sender)
                try write(view, "board-settings-menu-drag-insert-\(appearance)")
                let middle = ring(90, radius)
                sender.draggingLocation = menu.convert(middle, to: nil)
                MenuDragGhost.current?.move(toScreen: screen(middle))
                _ = menu.draggingUpdated(sender)
                try write(view, "board-settings-menu-drag-replace-\(appearance)")
                sender.draggingLocation = NSPoint(x: -100, y: -100)
                menu.draggingExited(sender)
                MenuDragGhost.current?.cancel()
                RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            }
            let sample = PublishedPlugin(id: PluginID("com.example.open-url"), releaseTitle: "Open URL", version: "1.0.0")
            let states: [PluginRepositoryModel.InstallState] = [.available, .downloading, .awaitingReview, .installed,
                                                                 .failed("No compatible release")]
            let cards = PluginLibraryCardGrid(states.map { state in
                MarketplaceRowView(.init(plugin: sample, state: state, icon: MenuItemIcon(symbolName: "link")), actions: .init(remove: { _ in }))
            })
            let cardSize = cards.measure(width: HostStyle.Settings.sideColumnWidth)
            let cardWindow = HostWindow(contentRect: NSRect(origin: .zero, size: cardSize), styleMask: [.borderless],
                                      backing: .buffered, defer: false)
            cardWindow.isReleasedWhenClosed = false
            cardWindow.appearance = NSApp.appearance
            cardWindow.contentView = cards
            defer { cardWindow.close() }
            try write(cards, "board-settings-marketplace-cards-\(appearance)")
            // Marketplace with a repository's releases, listed at once.
            let repositories = controller.model.pluginRepositories
            repositories.listReleases = { _, _ in
                PluginRepositoryListing(plugins: [
                    PublishedPlugin(id: PluginID("com.spinnet.bob"), releaseTitle: "Bob", version: "1.1.1",
                                    publishedAt: ISO8601DateFormatter().date(from: "2026-12-03T12:00:00Z"),
                                    releaseNotes: "Translate Selection sends the selected text to Bob and shows the result in Bob’s window. Polish Selection rewrites it in place. Both need Bob 1.10 or later.",
                                    releaseURL: URL(string: "https://github.com/vulpsecula/SpinnetPlugins/releases/tag/com.spinnet.bob/v1.1.1")),
                    PublishedPlugin(id: PluginID("com.spinnet.shottr"), releaseTitle: "Shottr", version: "1.0.1"),
                    PublishedPlugin(id: PluginID("com.spinnet.open-url"), releaseTitle: "Open URL", version: "1.0.0"),
                    PublishedPlugin(id: PluginID("com.spinnet.homebrew"), releaseTitle: "Homebrew", version: "1.5.0"),
                    PublishedPlugin(id: PluginID("com.spinnet.probe.current-app"), releaseTitle: "Current App", version: "2.0.1"),
                    PublishedPlugin(id: PluginID("com.spinnet.copy-selected-text"), releaseTitle: "Copy Selected Text", version: "1.0.1"),
                    PublishedPlugin(id: PluginID("com.spinnet.clipboard-history"), releaseTitle: "Clipboard History", version: "1.1.1"),
                    PublishedPlugin(id: PluginID("com.spinnet.cut"), releaseTitle: "Cut", version: "1.0.1"),
                    PublishedPlugin(id: PluginID("com.spinnet.paste"), releaseTitle: "Paste", version: "1.0.2"),
                    PublishedPlugin(id: PluginID("com.spinnet.open-application"), releaseTitle: "Open Application", version: "1.0.0")
                ], isTruncated: false)
            }
            repositories.runListingInBackground = { $0() }
            repositories.deliver = { $0() }
            controller.model.pluginsPanelTab = .marketplace
            try write(view, "board-settings-menu-marketplace-\(appearance)")
            @MainActor func detailButton(in content: NSView) -> NSButton? {
                if let button = content as? NSButton, button.title == "Bob details" { return button }
                return content.subviews.lazy.compactMap { detailButton(in: $0) }.first
            }
            try XCTUnwrap(detailButton(in: view)).performClick(nil)
            try write(view, "board-settings-menu-marketplace-details-\(appearance)")
            controller.model.pluginsPanelTab = .library
            controller.select(page: .appearance)
            controller.model.appearance.theme = MenuAppearanceConfiguration.Theme.system.rawValue
            controller.model.appearance.menuItemNames = MenuAppearanceConfiguration.MenuItemNames.iconOnly.rawValue
            controller.model.trigger.alternateActionMode = .alternateRing
            try write(view, "board-settings-appearance-\(appearance)")
            for page in [SettingsPage.general, .privacyAndPermissions, .about] {
                controller.select(page: page)
                try write(view, "board-settings-\(page.rawValue)-\(appearance)")
            }
            // Privacy at full length, as its board draws it.
            controller.window?.setContentSize(NSSize(width: 1_280, height: 1_260))
            controller.select(page: .privacyAndPermissions)
            try write(view, "board-settings-privacy-full-\(appearance)")
            controller.window?.setContentSize(NSSize(width: 1_280, height: 800))
            controller.select(page: .menu)
            controller.model.isOpenMenuPanelOpen = true
            try write(view, "board-settings-open-menu-\(appearance)")
            controller.model.isOpenMenuPanelOpen = false
            // Each column open, with every trigger set as on the board.
            let trigger = controller.model.trigger
            trigger.keyboardShortcut = MenuKeyboardShortcut(manualText: "⌃⌥Space")
            trigger.trackpadTrigger = .threeFingers
            trigger.mouseOpeningDelay = 0.2
            let granted = PrivacyPermissionsModel(grantStore: PluginCapabilityGrantStore(), manifests: { [] },
                                                     accessibilityPermissionCheck: { true }, defaults: .standard)
            granted.refreshSystemPermissionStatus(includingBackgroundOperations: false)
            for column in [OpenMenuPanel.Column.mouse, .keyboard, .trackpad] {
                try writeOpenMenuPanel(trigger: trigger, privacy: granted,
                                       column: column, name: "board-open-menu-\(column)-\(appearance)",
                                       opaqueBackground: true)
            }
        }
    }

    /// The small sheets of Settings: Plugin Removal with and without its
    /// data, and the first question of Clipboard History.
    /// What an edit leaves on the stage, the largest Menu Size, and the
    /// Configuration Sheet of a Plugin with one Action.
    func testStageEdits() throws {
        try eachAppearance { appearance in
            let controller = try makeBoardController()
            defer { controller.close() }
            let model = controller.model
            let view = try XCTUnwrap(controller.window?.contentView)
            controller.select(page: .menu)
            XCTAssertTrue(model.menuEditor.deleteSlot(at: 1))
            try write(view, "stage-slot-deleted-\(appearance)")
            model.menuEditor.undoSlotEdit()

            controller.select(page: .appearance)
            model.appearance.menuSize = "150"
            model.appearance.menuItemNames = "Icon Only"
            try write(view, "stage-appearance-largest-\(appearance)")
            model.appearance.reset()
            try write(view, "stage-appearance-reset-\(appearance)")

            let sheet = SlotConfigurationSheetViewController(editor: model.editor, slotIndex: 1, onSaved: { _ in },
                                                             onOpenPluginSettings: { _ in })
            try writeSheet(sheet, "sheet-one-action-\(appearance)")
        }
    }

    /// What Settings says in place: a Plugin waiting its turn in the
    /// Marketplace, the way to an installed one, a search without a match, a
    /// list that could not be refreshed, what was updated, and a Slot whose
    /// Menu Item misses access.
    func testSettingsNotices() throws {
        try eachAppearance { appearance in
            let controller = try makeBoardController()
            defer { controller.close() }
            let model = controller.model, repositories = model.pluginRepositories
            let view = try XCTUnwrap(controller.window?.contentView)
            controller.select(page: .menu)
            @MainActor func find<View: NSView>(_ type: View.Type, in content: NSView, where fits: @escaping (View) -> Bool = { _ in true }) -> View? {
                if let found = content as? View, fits(found) { return found }
                return content.subviews.lazy.compactMap { find(type, in: $0, where: fits) }.first
            }
            @MainActor func search(_ text: String) throws {
                let row = try XCTUnwrap(find(PluginLibraryPanelView.self, in: view)).searchRow
                row.field.stringValue = text
                row.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
            }
            var fails = false
            let plugins = [("bob", "Bob"), ("shottr", "Shottr"), ("open-url", "Open URL"), ("cut", "Cut"), ("smart-jump", "Smart Jump"),
                           ("translator", "Translator")]
                .map { PublishedPlugin(id: PluginID("com.spinnet.\($0.0)"), releaseTitle: $0.1, version: "1.0.0") }
            repositories.listReleases = { _, _ in
                guard !fails else { throw PluginUpdateError.offline }
                return PluginRepositoryListing(plugins: plugins, isTruncated: false)
            }
            repositories.lookUpRelease = { _, _, _ in throw PluginUpdateError.offline }
            repositories.runListingInBackground = { $0() }
            repositories.runInBackground = { _ in }
            repositories.deliver = { $0() }
            model.pluginsPanelTab = .marketplace
            view.layoutSubtreeIfNeeded()
            fails = true
            repositories.refresh()
            try write(view, "notices-marketplace-refresh-\(appearance)")
            fails = false
            repositories.refresh()
            repositories.install(plugins[0])
            repositories.install(plugins[1])
            let filter = try XCTUnwrap(find(SettingsColumnPopUpButton.self, in: view) { $0.title == "Filter Marketplace" })
            filter.makeMenu().performActionForItem(at: 0)
            view.layoutSubtreeIfNeeded()
            let row = try XCTUnwrap(find(MarketplaceRowView.self, in: view) { $0.content.state == .installed })
            var new = row.content
            new.isNew = true
            row.update(new, actions: row.actions)
            row.pointerMoved(inside: true)
            try write(view, "notices-marketplace-\(appearance)")
            row.pointerMoved(inside: false)
            row.actions.showInLibrary?(row.content.plugin.id)
            try write(view, "notices-marketplace-to-library-\(appearance)")
            model.pluginsPanelTab = .marketplace
            view.layoutSubtreeIfNeeded()
            filter.makeMenu().performActionForItem(at: 1)
            try search("Translator")
            try write(view, "notices-marketplace-search-\(appearance)")
            model.pluginsPanelTab = .library
            view.layoutSubtreeIfNeeded()
            try search("chrome")
            try write(view, "notices-library-search-\(appearance)")
            try search("")
            let updated = try XCTUnwrap(model.editor.installedPlugins.manifest(PluginID("com.spinnet.coffee")))
            model.pluginUpdates.recordApplication(of: updated, replacing: nil, error: nil)
            try write(view, "notices-library-updated-\(appearance)")
            model.pluginUpdates.recordApplication(of: updated, replacing: nil, error: PluginUpdateError.offline)
            try write(view, "notices-library-not-updated-\(appearance)")
            let toast = HostToastPresenter(schedule: { _, _ in })
            for (name, title, detail, symbol, action) in [
                ("undo", "Removed Slot 3, Window Position", nil, nil, "Undo"),
                ("access", "Spotify is not connected", nil, "exclamationmark.circle", "Connect"),
                ("failed", "The Menu was not changed", "Slot 3 has no Menu Item.", nil, nil)
            ] as [(String, String, String?, String?, String?)] {
                toast.present(for: 8) { chip in
                    chip.text = title
                    chip.reason = detail
                    chip.symbolName = symbol
                    if let action { chip.setAction(action, accessibilityLabel: action) {} }
                }
                let panel = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.accessibilityLabel() == "Spinnet toast" })
                try write(try XCTUnwrap(panel.contentView), "notices-toast-\(name)-\(appearance)")
            }
            toast.dismiss()
        }
    }

    func testSettingsSheets() throws {
        try eachAppearance { appearance in
            for keeps in [true, false] {
                let removal = PluginRemovalSheetViewController(
                    title: "Remove Translator?", consequence: "Slot 6 becomes unavailable",
                    kept: PluginKeptData(hasSettings: true, credentialCount: 1, bytes: 48_000),
                    icon: MenuItemIcon(symbolName: "globe"), onRemove: { _ in }, onCancel: {})
                _ = removal.view
                removal.keepsData.isOn = keeps
                removal.keepsData.sendAction(removal.keepsData.action, to: removal.keepsData.target)
                try writeSheet(removal, "settings-sheet-removal-\(keeps ? "keep" : "delete")-\(appearance)")
            }
            let defaults = try XCTUnwrap(UserDefaults(suiteName: "UISnapshotTests.sheets"))
            defer { defaults.removePersistentDomain(forName: "UISnapshotTests.sheets") }
            let clipboard = ClipboardHistorySettingsModel(store: nil, defaults: defaults)
            try writeSheet(ClipboardCollectionSheetViewController(model: clipboard), "settings-sheet-collection-\(appearance)")
            let repositories = fixtureRepositories()
            for value in ["", "not a repository"] {
                let sheet = AddRepositorySheetViewController(repositories: repositories, onClose: {})
                _ = sheet.view
                sheet.repositoryField.stringValue = value
                if !value.isEmpty { _ = repositories.addRepository(value) }
                sheet.applyModelState()
                try writeSheet(sheet, "settings-sheet-add-repository\(value.isEmpty ? "" : "-refused")-\(appearance)")
            }
        }
    }

    private func writeSheet(_ controller: NSViewController, _ name: String) throws {
        let sheet = HostWindow(contentRect: controller.view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        sheet.contentViewController = controller
        sheet.backgroundColor = HostStyle.Chrome.window
        sheet.isReleasedWhenClosed = false
        sheet.appearance = NSApp.appearance
        if Self.capturesOnScreen { sheet.setFrameOrigin(NSPoint(x: -6000, y: 0)) }
        defer { sheet.close() }
        sheet.contentView?.layoutSubtreeIfNeeded()
        try write(controller.view, name)
    }

    /// The Homebrew-Services board: its rows, before the first answer,
    /// nothing to show, and a failed read.
    func testHomebrewServicesWindow() throws {
        func service(_ name: String, _ status: String, own: Bool = true) -> JSONValue {
            .object(["name": .string(name), "status": .string(status), "user_owned": .bool(own)])
        }
        let answers: [(String, () throws -> [JSONValue]?)] = [
            ("rows", { [service("postgresql@16", "started"), service("redis", "none"), service("mysql", "error"), service("unbound", "started", own: false)] }),
            ("reading", { nil }), ("none", { [] }),
            ("failed", { throw PluginHostServiceError.failed("Homebrew timed out.") })
        ]
        try eachAppearance { appearance in
            for (name, answer) in answers {
                let model = ReviewedServicesSurface(authorizeRead: {}, read: { _ in .object(["services": .array(try answer() ?? [])]) },
                                                    authorizeControl: { _, _ in }, control: { _, _, _ in },
                                                    background: { if (try? answer()) != .some(nil) { $0() } }, executor: { $0() }, schedule: { _, _ in })
                model.setVisible(true)
                let view = ReviewedServicesView()
                view.update(model)
                try writeOffscreen(view, size: ReviewedServicesView.boardSize, name: "homebrew-services-\(name)-\(appearance)")
            }
        }
    }

    func testSettingsPages() throws {
        try eachAppearance { appearance in
            let controller = try makeController()
            defer { controller.close() }
            controller.model.appearance.textScale = Self.textScale
            let view = try XCTUnwrap(controller.window?.contentView)
            for page in SettingsPage.allCases {
                controller.select(page: page)
                try write(view, "settings-\(page.rawValue)-\(appearance)")
            }
            try writePrivacyBoard(appearance)
            // The Open Menu panel, as the sidebar's foot opens it.
            for column in [OpenMenuPanel.Column.mouse, .keyboard, .trackpad] {
                try writeOpenMenuPanel(trigger: controller.model.trigger, privacy: controller.model.privacy,
                                       column: column, name: "settings-open-menu-panel-\(column)-\(appearance)",
                                       opaqueBackground: false)
            }
        }
    }

    private func writePrivacyBoard(_ appearance: String) throws {
        let registry = PluginRegistry()
        let command = CommandDeclaration(id: CommandID("board.run"), title: "Run", execution: .javascript, script: "run.js")
        let translator = PluginID("com.example.translator")
        let examples: [(PluginID, String, String, [PluginCapability])] = [
            (translator, "Translator", "character.bubble", [.readSelectedText, .contactHTTPS, .writeClipboard]),
            (PluginID("com.example.clipboard"), "Clipboard History", "doc.on.clipboard", [.readSelectedText, .writeClipboard]),
            (PluginID("com.example.screenshot"), "Screenshot", "camera.viewfinder", [.captureScreen]),
            (PluginID("com.example.smart-jump"), "Smart Jump", "app.badge", [.openURL, .readSelectedText])
        ]
        for (id, name, symbol, capabilities) in examples {
            let scopes = id == translator ? [PluginCapabilityScope(capability: .contactHTTPS, commandIDs: [command.id],
                                                                  httpsHosts: ["example.com"])] : []
            let manifest = try PluginManifest(id: id, name: name, version: "1.0.0", icon: .symbol(symbol),
                                              capabilities: capabilities,
                                              capabilityScopes: scopes, commands: [command])
            try registry.register(PluginPackage(rootURL: directory, manifest: manifest))
        }
        let legacy = try PluginManifest(id: PluginID("com.example.legacy-tabs"), name: "Legacy Tabs",
                                        version: "1.0.0", commands: [command])
        registry.recordRefused(RefusedPlugin(id: legacy.id, installed: InstalledPlugin(legacy), reason: "Unsupported version"))
        let editor = HostConfigurationEditor(registry: registry, configuration: try HostConfiguration(
            actions: [], menu: MenuConfiguration(slots: Array(repeating: .empty, count: 8))))
        let suite = "UISnapshotTests.privacy.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsWindowModel(editor: editor, metadata: .current, defaults: defaults,
                                        accessibilityPermissionCheck: { true },
                                        mouseInputConflictCheck: { _, _ in [] }, trackpadConflictCheck: { _ in [] })
        model.appearance.textScale = Self.textScale
        model.trigger.isEnabled = true
        model.trigger.mouseButton = 4
        model.trigger.keyboardShortcut = MenuKeyboardShortcut(manualText: "⌃⌥Space")
        model.trigger.trackpadTrigger = .threeFingers
        model.clipboardHistory.collectionEnabled = true
        model.clipboardHistory.retention = .oneWeek
        model.clipboardHistory.addExcludedApplication(bundleID: "com.1password.1password")
        model.pluginData.runInBackground = { $0() }
        model.pluginData.deliver = { $0() }
        model.pluginData.retainedPluginData = { [RetainedPluginData(id: PluginID("com.example.bob"), name: "Bob", source: .unknown)] }
        model.pluginData.keptData = { id in
            id == translator ? PluginKeptData(hasSettings: true, credentialCount: 1, bytes: 48_000, addedHosts: ["self.example.org"]) : PluginKeptData(bytes: id.rawValue.hasSuffix("bob") ? 12_000 : 0)
        }
        model.pluginData.refresh()
        model.selectPage(.privacyAndPermissions)

        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 1260),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSApp.appearance
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = HostStyle.Chrome.window
        let root = SettingsRootViewController(model: model, openURL: { _ in false })
        let size = NSSize(width: 1280, height: 1260)
        root.view.frame = NSRect(origin: .zero, size: size)
        window.contentViewController = root
        window.setContentSize(size)
        defer { window.close() }
        try write(root.view, "settings-privacy-full-\(appearance)")
    }

    private func writeOpenMenuPanel(trigger: MenuTriggerModel, privacy: PrivacyPermissionsModel,
                                    column: OpenMenuPanel.Column, name: String, opaqueBackground: Bool) throws {
        let panel = OpenMenuPanelView(trigger: trigger, privacy: privacy, openAccessibilitySettings: {},
                                      initiallyOpen: column, castsShadows: false)
        panel.frame = NSRect(origin: .zero, size: panel.intrinsicContentSize)
        let window = HostWindow(contentRect: panel.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSApp.appearance
        defer { window.close() }
        if opaqueBackground {
            let root = HostView()
            root.frame = panel.frame
            window.contentView = root
            root.effectiveAppearance.performAsCurrentDrawingAppearance {
                root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            }
            root.addSubview(panel)
            try write(root, name)
        } else {
            window.contentView = panel
            try write(panel, name)
        }
    }

    // MARK: - Menu

    private static func sampleItems() throws -> [MenuSlotPresentation] {
        let titles = ["Screenshot", "Clipboard", "Window", "Spotify", "Keep Awake", "Translate", "Homebrew", "Monitor"]
        let symbols = ["camera.viewfinder", "doc.on.clipboard", "rectangle.split.2x1", nil, "cup.and.saucer",
                       "character.bubble", nil, "gauge.with.dots.needle.33percent"]
        return try titles.enumerated().map { index, title in
            let primary = ActionID("primary-\(index)")
            let alternates = index == 0 ? [ActionID("window"), ActionID("full")] : []
            let item = MenuItemPresentation(
                configuration: try MenuItemConfiguration(primaryActionID: primary, alternateActionIDs: alternates),
                primaryAction: MenuActionPresentation(actionID: primary, title: title, availability: .available),
                alternateActions: index == 0 ? [
                    MenuActionPresentation(actionID: alternates[0], title: "Capture Window", availability: .available),
                    MenuActionPresentation(actionID: alternates[1], title: "Capture Full Screen", availability: .available)
                ] : [],
                icon: symbols[index].map { MenuItemIcon(symbolName: $0) } ?? .neutral)
            return .occupied(item)
        }
    }

    static func wallpaper(size: NSSize, dark: Bool) -> NSView {
        let view = NSView(frame: NSRect(origin: .zero, size: size))
        view.wantsLayer = true
        let gradient = CAGradientLayer()
        gradient.frame = view.bounds
        gradient.colors = dark
            ? [NSColor(srgbRed: 0.16, green: 0.2, blue: 0.33, alpha: 1).cgColor, NSColor(srgbRed: 0.07, green: 0.08, blue: 0.14, alpha: 1).cgColor]
            : [NSColor(srgbRed: 0.86, green: 0.91, blue: 1, alpha: 1).cgColor, NSColor(srgbRed: 0.74, green: 0.8, blue: 0.95, alpha: 1).cgColor]
        view.layer?.addSublayer(gradient)
        return view
    }

    func testRuntimeMenuAtEachSize() throws {
        let slots = try Self.sampleItems()
        try eachAppearance { appearance in
            for size in MenuAppearanceConfiguration.Size.allCases {
                let view = RadialMenuView(slots: slots)
                view.applyAppearance(MenuAppearanceConfiguration(menuSize: size.rawValue))
                // A wallpaper behind the Menu, as on the canvas; the blur
                // itself is not captured.
                let wallpaper = Self.wallpaper(size: view.bounds.size, dark: appearance == "dark")
                wallpaper.addSubview(view)
                let window = HostWindow(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = wallpaper
                try write(wallpaper, "menu-runtime-\(size.rawValue.lowercased())-\(appearance)")
                let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
                let point = CGPoint(x: center.x, y: center.y + view.geometryLayout.itemCenterRadius)
                if let event = NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [], timestamp: 0,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                  clickCount: 0, pressure: 0) {
                    view.mouseMoved(with: event)
                }
                try write(wallpaper, "menu-runtime-selected-\(size.rawValue.lowercased())-\(appearance)")
                window.close()
            }
        }
    }

    // MARK: - Plugin View

    func testPluginViewForm() throws {
        try eachAppearance { appearance in
            let harness = try PluginViewHarness()
            try harness.present(PluginViewHarness.form(
                title: "Greeter",
                fields: [.object(["key": .string("name"), "kind": .string("text"), "title": .string("Name")]),
                         .object(["key": .string("greet"), "kind": .string("toggle"), "title": .string("Include a greeting")])],
                actions: [.object(["id": .string("greet"), "title": .string("Greet")])]))
            let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
            let window = PluginViewPanelWindow(model: model)
            defer { window.close() }
            show(window)
            try write(try XCTUnwrap(window.contentView), "plugin-view-form-\(appearance)")
        }
    }

    /// Opens a Plugin View's panel; one the window server draws opens beyond
    /// the user's screens, where it covers nothing.
    private func show(_ window: PluginViewPanelWindow) {
        guard Self.capturesOnScreen else { return window.show(near: NSPoint(x: 600, y: 700)) }
        let beyond = NSRect(x: -6000, y: 0, width: 1440, height: 1100)
        window.screens = { [PluginPanelScreen(frame: beyond, visible: beyond)] }
        window.show(near: NSPoint(x: beyond.midX, y: beyond.midY))
    }

    // MARK: - Plugin Pages

    /// Plugin Pages in the real panel, from the published fixtures where
    /// they draw the same in every run: a grid with its search row and the
    /// insertion target, a list with icons, a form, metric cards, a task's
    /// progress, a list with its detail, an empty activity list, and
    /// adaptive cards with and without a viewport fit. Drawn through the
    /// panel, so the same test draws either toolkit.
    func testPluginPages() throws {
        let fixtures = TestRepository.root.appendingPathComponent("PluginAPI/fixtures", isDirectory: true)
        func fixture(_ path: String) throws -> JSONValue {
            let answer = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: fixtures.appendingPathComponent(path)))
            guard case .object(let members) = answer, let page = members["page"] else {
                throw PluginPageBoardError.noPage(path)
            }
            return page
        }
        let pages: [(board: String, page: () throws -> JSONValue)] = [
            ("plugin-page-grid", { PageHarness.search(items: (1...24).map { "\($0)" }) }),
            ("plugin-page-list", { try fixture("pages/answers/brew-list-icons.json") }),
            ("plugin-page-form", { try fixture("pages/answers/compose-note.json") }),
            ("plugin-page-cards", { try fixture("pages/answers/monitor-metrics.json") }),
            ("plugin-page-progress", { try fixture("pages/answers/brew-task-running.json") }),
            ("plugin-page-detail", { try fixture("pages/answers/clips-detail.json") }),
            ("plugin-page-activities", { try fixture("pages/answers/activity-list.json") }),
            ("plugin-page-adaptive", { try fixture("adaptive-cards/cards.json") }),
            ("plugin-page-viewport", { try fixture("adaptive-layout/viewport.json") })
        ]
        for (board, page) in pages {
            try eachAppearance { appearance in
                let harness = try PageHarness()
                try harness.open(try page())
                let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
                let window = PluginViewPanelWindow(pageModel: model)
                defer { window.close() }
                show(window)
                try write(try XCTUnwrap(window.contentView), "\(board)-\(appearance)")
            }
        }
    }

    private enum PluginPageBoardError: Error { case noPage(String) }

    // MARK: - Host Confirmation

    /// Every step of the Welcome Guide, and the states its stage and practice
    /// take, over a Host with no Menu Item yet.
    func testWelcomeGuide() throws {
        try eachAppearance { appearance in
            for chinese in [false, true] {
                try HostLocalization.withLanguage(chinese ? .simplifiedChinese : .english) {
                    let suite = "UISnapshotTests.guide.\(UUID())"
                    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
                    defer { defaults.removePersistentDomain(forName: suite) }
                    var granted = false
                    let registry = PluginRegistry()
                    let editor = HostConfigurationEditor(registry: registry, configuration: try HostConfiguration(
                        actions: [], menu: MenuConfiguration(slots: Array(repeating: .empty, count: 8))))
                    let model = SettingsWindowModel(editor: editor, metadata: .current, defaults: defaults,
                                                    accessibilityPermissionCheck: { granted }, mouseInputConflictCheck: { _ in [] })
                    model.appearance.textScale = Self.textScale
                    model.trigger.keyboardShortcut = MenuKeyboardShortcut(manualText: "⌃⌥Space")
                    model.openWelcomeGuide()
                    let guide = WelcomeGuideSheetViewController(model: model, openURL: { _ in true }, openAccessibilitySettings: {})
                    let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 640), styleMask: [.titled, .fullSizeContentView],
                                            backing: .buffered, defer: false)
                    window.titlebarAppearsTransparent = true
                    window.titleVisibility = .hidden
                    window.isReleasedWhenClosed = false
                    window.contentViewController = guide
                    if Self.capturesOnScreen { window.center(); window.orderFrontRegardless() }
                    defer { window.close() }
                    let suffix = "\(chinese ? "zh" : "en")-\(appearance)"
                    @MainActor func snap(_ name: String) throws { try write(guide.view, "guide-\(name)-\(suffix)") }
                    try snap("1-welcome")
                    model.welcomeGuide.next()
                    try snap("2-permissions")
                    model.welcomeGuide.next()
                    granted = true
                    model.privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false)
                    try snap("3-trigger")
                    model.welcomeGuide.next()
                    try snap("4-plugins")
                    let packages = try OfficialPluginFixtures.all()
                    for package in packages where OfficialPlugin.starterMenu.contains(package.manifest.id) {
                        try registry.register(package)
                    }
                    model.welcomeGuide.next()
                    try snap("5-add-marketplace")
                    try registry.register(try XCTUnwrap(packages.first { $0.manifest.id == OfficialPlugin.smartJump }))
                    model.menuEditor.refreshMenuSlots()
                    model.welcomeGuide.objectWillChange.send()
                    try snap("5-add-library")
                    XCTAssertTrue(model.addToMenuInWelcomeGuide(OfficialPlugin.smartJump))
                    try snap("5-add-placed")
                    model.welcomeGuide.next()
                    try snap("6-practice")
                    model.menuDidOpen()
                    model.actionWillRun(of: OfficialPlugin.copySelectedText)
                    try snap("6-practice-opened")
                    model.welcomeGuide.practice.setParts([.openMenu, .openLink])
                    try snap("6-practice-link")
                    let stage = try XCTUnwrap(guide.view.subviews.compactMap { $0 as? WelcomeGuideStageView }.first)
                    for (name, lesson) in [("7-every", WelcomeGuideLesson.everyApp), ("8-one", .oneApp)] {
                        model.welcomeGuide.next()
                        for act in lesson.acts.indices {
                            stage.play(act: act)
                            try snap("\(name)-\(act + 1)")
                        }
                    }
                }
            }
        }
    }

    func testHostConfirmation() throws {
        let packageRows = [
            ("node", "22.1.0 → 22.3.0"), ("ripgrep", "14.0 → 14.1"), ("wget", "1.24.4 → 1.24.5")
        ].map { name, versions in
            HostConfirmationDetails.Row(id: name, title: .verbatim(name), detail: [],
                                         packageName: name, packageVersions: .verbatim(versions))
        }
        let details = try HostConfirmationDetails(title: "Packages and Changes", summary: "", rows: packageRows)
        let notes = RunningAppIdentity(processIdentifier: -1, bundleIdentifier: "com.apple.Notes", launchDate: nil, name: "Notes")
        let cases: [(String, HostConfirmation, HostConfirmationRequester?, String?)] = [
            ("quit", .exit(.quit, of: "Notes", requestedBy: "Current App", target: notes),
             .init(name: "Current App", icon: .init(symbolName: "macwindow")), nil),
            ("upgrade", .init(title: "Upgrade 3 packages?",
                              message: "Homebrew runs as you. If macOS needs your password, it asks for it directly; Spinnet never sees it.",
                              confirmTitle: "Upgrade", isDestructive: false, details: details),
             .init(name: "Homebrew", icon: .init(symbolName: "shippingbox")), nil),
            ("clear", .init(title: "Delete all retained clipboard entries?",
                            message: "This cannot be undone. Collection and Plugin grants do not change.",
                            confirmTitle: "Clear History", isDestructive: true), nil, "Clipboard History")
        ]
        try eachAppearance { appearance in
            for (name, confirmation, requester, hostName) in cases {
                let sheet = HostConfirmationSheetView(confirmation: confirmation, requester: requester,
                    width: HostStyle.confirmationWidth(for: confirmation), maximumHeight: 640,
                    embedded: false, hostName: hostName, respond: { _ in })
                let content = HostConfirmationPanelContentView(sheet: sheet)
                try writeOffscreen(content, size: content.fittingSize, name: "host-confirmation-\(name)-\(appearance)")
            }
        }
    }

    func testHostToast() throws {
        try eachAppearance { appearance in
            let presenter = HostToastPresenter(schedule: { _, _ in })
            for (name, text) in [("copied", "Copied"), ("no-target", "No target was shown")] {
                presenter.show(text)
                let panel = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.accessibilityLabel() == "Spinnet toast" })
                try write(try XCTUnwrap(panel.contentView), "host-toast-\(name)-\(appearance)")
            }
            presenter.dismiss()
        }
    }

    /// The chip with the shadow the window server casts around it, over a
    /// plain grey; its window sits beyond the screens, out of the user's way.
    /// Windows as the window server draws them, the first in front.
    private func capture(_ windows: [NSWindow]) -> CGImage? {
        var numbers = windows.map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
        let list = numbers.withUnsafeMutableBufferPointer {
            CFArrayCreate(nil, $0.baseAddress, windows.count, nil)
        }
        return list.flatMap { CGImage(windowListFromArrayScreenBounds: .null, windowArray: $0, imageOption: [.bestResolution]) }
    }

    func testHostToastShadowOnScreen() throws {
        guard Self.capturesOnScreen else { throw XCTSkip("Needs SPINNET_UI_SNAPSHOT_ONSCREEN=1") }
        let beyond = CGRect(x: -6000, y: 0, width: 1440, height: 900)
        let placement = HostFeedbackPlacement(screens: { [FocusedWindowScreen(frame: beyond, visibleFrame: beyond)] },
                                              pointer: { NSPoint(x: beyond.midX, y: beyond.midY) })
        try eachAppearance { appearance in
            let presenter = HostToastPresenter(placement: placement, schedule: { _, _ in })
            defer { presenter.dismiss() }
            presenter.present(for: nil) { chip in
                chip.text = "Safari removed from Never Collect From"
                chip.setAction("Undo", perform: {})
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            // The chip's window over its shadow's.
            let captured = try XCTUnwrap(capture([presenter.window, presenter.shadow.window]))
            let area = CGRect(x: 0, y: 0, width: captured.width + 80, height: captured.height + 80)
            let context = try XCTUnwrap(CGContext(data: nil, width: Int(area.width), height: Int(area.height), bitsPerComponent: 8,
                                                  bytesPerRow: 0, space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(gray: appearance == "dark" ? 0.35 : 0.94, alpha: 1)
            context.fill(area)
            context.draw(captured, in: CGRect(x: 40, y: 40, width: captured.width, height: captured.height))
            try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage())).representation(using: .png, properties: [:]))
                .write(to: directory.appendingPathComponent("host-toast-shadow-\(appearance).png"))
        }
    }

    func testPluginViewFrameStates() throws {
        try eachAppearance { appearance in
            for state in ["default", "pinned", "error"] {
                let content = HostView()
                let panel = PluginPanelSurfaceView(content: content)
                let header = PluginFrameTitleBarView()
                let isPinned = state == "pinned"
                let isError = state == "error"
                let title = isError ? "Translator" : isPinned ? "Emoji" : "Greeter"
                let subtitle = isError ? "Selection to German" : isPinned ? "Search by name" : "Say hello"
                header.update(title: title, subtitle: subtitle, isPinned: isPinned, togglePin: {}, close: {},
                              isBusy: isPinned, operationBusy: nil)
                content.addSubview(header)
                header.frame.size = header.size(forWidth: 440)
                let picture = HostCard(padding: 0)
                let height: CGFloat = isError ? 96 : 180
                var top = header.frame.maxY
                if isError {
                    let error = PluginFrameErrorBannerView()
                    error.update(message: "Spinnet needs your permission to write to the clipboard.",
                                 guidance: nil, repairTitle: "Open Plugin Settings", repair: {})
                    error.frame = NSRect(origin: NSPoint(x: 8, y: top), size: error.size(forWidth: 424))
                    content.addSubview(error)
                    top = error.frame.maxY + 12
                }
                // A surface stand-in on the 8 lane (DESIGN.md, Host panels).
                picture.frame = NSRect(x: 8, y: top, width: 424, height: height)
                picture.layer?.cornerRadius = 14
                content.addSubview(picture)
                let total = picture.frame.maxY + (isError ? 36 : 8)
                if isError {
                    let line = PluginFrameTargetLineView()
                    let app = InsertionTargetApp(processIdentifier: -1, bundleIdentifier: "com.apple.Notes", launchDate: nil, name: "Notes")
                    line.update(text: "Inserts into Notes", app: app)
                    line.frame = NSRect(origin: NSPoint(x: 0, y: picture.frame.maxY), size: line.size(forWidth: 440))
                    content.addSubview(line)
                }
                if isPinned {
                    let toast = PluginFrameToastView()
                    toast.update("Copied", animated: false)
                    let size = toast.size(forWidth: 440)
                    toast.frame = NSRect(origin: NSPoint(x: (440 - size.width) / 2, y: total - size.height), size: size)
                    content.addSubview(toast)
                }
                try writeOffscreen(panel, size: NSSize(width: 440, height: total), name: "plugin-view-frame-\(state)-\(appearance)")
            }
        }
    }

    func testHostActivityMenu() throws {
        let activities = HostActivities()
        _ = try activities.register(owner: PluginID("keep-awake"), pluginName: "Keep Awake", kind: "keep_awake",
                                    status: "Until stopped", stop: {})
        let running = try activities.register(owner: PluginID("brew"), pluginName: "Homebrew", kind: "task",
                                              status: "Running", removesOnStop: false, stop: {})
        activities.updateTask(running.id, status: "Running", detail: .object([
            "name": .string("Upgrading 3 packages"), "status": .string("running"), "stage": .string("fetching")
        ]), startedAt: Date().addingTimeInterval(-72))
        let ended = try activities.register(owner: PluginID("brew"), pluginName: "Homebrew", kind: "task",
                                            status: "Ended: awaiting restart", removesOnStop: false, stop: {})
        activities.updateTask(ended.id, status: "Ended: awaiting restart", detail: .object([
            "name": .string("Update Catalog"), "status": .string("ended"), "stage": .string("finished"),
            "result": .object(["outcome": .string("awaiting restart")])
        ]), endedAt: Date().addingTimeInterval(-240))
        let controller = StatusItemController(openSettings: {}, quit: {}, activities: activities)
        try eachAppearance { appearance in
            let menu = controller.makeMenu()
            let rows: [HostActivityMenuRow] = menu.items.compactMap { item in
                guard let row = item.view as? HostActivityMenuRow else { return nil }
                item.view = nil
                return row
            }
            let size = NSSize(width: 340, height: CGFloat(rows.count) * 52)
            let content = HostView()
            content.frame = NSRect(origin: .zero, size: size)
            content.layer?.backgroundColor = (appearance == "light" ? NSColor.white : HostStyle.rgb(0x1E1E20)).cgColor
            for (index, row) in rows.enumerated() {
                row.autoresizingMask = []
                row.frame = NSRect(x: 0, y: CGFloat(index) * 52, width: 340, height: 52)
                content.addSubview(row)
            }
            try writeOffscreen(content, size: size, name: "host-activity-rows-\(appearance)")
        }
    }

    private func writeOffscreen(_ view: NSView, size: NSSize, name: String) throws {
        view.frame.size = size
        let window = HostWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.close() }
        try write(view, name)
    }

    // MARK: - Task details

    /// The Task details window for a Homebrew upgrade: waiting to run, and
    /// ended waiting for a restart with its output cut short. Drawn through
    /// the window controller, so the same test draws either toolkit.
    func testTaskDetailWindow() throws {
        let activities = HostActivities()
        let task = try activities.register(owner: PluginID("brew"), pluginName: "Homebrew", kind: "task",
                                           status: "Queued", stop: {})
        let output = """
        ==> Upgrading node
        ==> Downloading bottle
        ######## 100.0%
        ==> Pouring node--22.3.0
        ==> Upgrading ripgrep
        """
        let states: [(name: String, status: String, detail: JSONValue)] = [
            ("running", "Running", .object(["name": .string("Upgrading 3 packages"), "status": .string("running"),
                                              "stage": .string("fetching"), "output": .string(output)])),
            ("needs-you", "Ended: awaiting restart", .object([
                "name": .string("Update Catalog"), "status": .string("ended"), "stage": .string("finished"),
                "result": .object(["outcome": .string("awaiting restart")]),
                "output": .string("==> Updating Homebrew\nAlready up-to-date.\n==> A restart is required to finish.")])),
        ]
        let windows = TaskDetailWindows(activities: activities)
        for state in states {
            activities.updateTask(task.id, status: state.status, detail: state.detail,
                                  endedAt: Date().addingTimeInterval(-240), startedAt: Date().addingTimeInterval(-72))
            let title = try XCTUnwrap(activities.list().first { $0.id == task.id }).localizedName
            try eachAppearance { appearance in
                windows.show(task.id)
                let window = try XCTUnwrap(NSApp.windows.last { $0.isVisible && $0.title == title })
                defer { window.close() }
                restore(window, contentSize: NSSize(width: 370, height: 420))
                try write(try XCTUnwrap(window.contentView), "task-detail-\(state.name)-\(appearance)")
            }
        }
    }

    // MARK: - Activation reminder

    /// The reminder an Official Build shows after its Trial, with Buy.
    func testActivationReminderWindow() throws {
        let suite = "UISnapshotTests.activation.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let activation = ActivationModel(isOfficialBuild: false, store: RecordedActivationStore(), defaults: defaults,
                                         purchaseURL: URL(string: "https://example.com/buy"))
        try eachAppearance { appearance in
            let controller = ActivationReminderWindowController(activation: activation, enterCode: {}, openURL: { _ in true })
            controller.showWindow(nil)
            defer { controller.close() }
            try write(try XCTUnwrap(controller.window?.contentView), "activation-reminder-\(appearance)")
        }
    }

    // MARK: - Clipboard History

    func testClipboardHistoryWindow() throws {
        let snapshot = try Self.clipboardSnapshot(state: "collecting")
        try eachAppearance { appearance in
            let controller = ClipboardHistoryWindow(
                pluginID: PluginID("com.example.history"), pins: PluginViewPins(defaults: nil),
                query: { _ in snapshot }, restoration: { _ in [] },
                turnOnCollection: {}, openPluginSettings: {}, openIgnoredApplications: {},
                clearHistory: { $0(nil) }, deleteCopies: { $1(nil) }, notify: { _ in }, paster: ClipboardHistoryPaster())
            controller.present()
            let deadline = Date().addingTimeInterval(2)
            while controller.model.snapshot == nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            controller.model.isPinned = true
            restore(try XCTUnwrap(controller.window), contentSize: NSSize(width: 640, height: 640))
            try write(try XCTUnwrap(controller.window?.contentView), "clipboard-history-\(appearance)")
            var filtered = ClipboardHistoryBrowsing()
            filtered.kind = .text
            func header(in view: NSView) -> ClipboardHistoryHeaderView? {
                (view as? ClipboardHistoryHeaderView) ?? view.subviews.lazy.compactMap(header).first
            }
            try XCTUnwrap(controller.window?.contentView.flatMap(header)).onBrowsingChange(filtered)
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            try write(try XCTUnwrap(controller.window?.contentView), "clipboard-history-filtered-\(appearance)")
            controller.close()
        }
    }

    /// Clipboard History in the states its one board does not show: off,
    /// with a copy of each kind; off with nothing retained; and refused by
    /// the Plugin's grant. Drawn through the window controller, so the same
    /// test draws either toolkit.
    func testClipboardHistoryStates() throws {
        let states: [(name: String, query: (Int) throws -> ClipboardHistorySnapshot)] = [
            ("off", { _ in try Self.clipboardSnapshot(state: "off") }),
            ("off-empty", { _ in try Self.clipboardSnapshot(state: "off", entries: []) }),
            ("denied", { _ in throw PluginHostServiceError.capabilityDenied(.readClipboardHistory) }),
        ]
        for state in states {
            try eachAppearance { appearance in
                let controller = ClipboardHistoryWindow(
                    pluginID: PluginID("com.example.history"), pins: PluginViewPins(defaults: nil),
                    query: state.query, restoration: { _ in [] },
                    turnOnCollection: {}, openPluginSettings: {}, openIgnoredApplications: {},
                    clearHistory: { $0(nil) }, deleteCopies: { $1(nil) }, notify: { _ in }, paster: ClipboardHistoryPaster())
                controller.present()
                defer { controller.close() }
                restore(try XCTUnwrap(controller.window), contentSize: NSSize(width: 640, height: 640))
                let deadline = Date().addingTimeInterval(2)
                while controller.model.snapshot == nil, controller.model.error == nil, Date() < deadline {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                }
                try write(try XCTUnwrap(controller.window?.contentView), "clipboard-history-\(state.name)-\(appearance)")
            }
        }
    }

    /// A copy's detail window: text to edit, which says that saving keeps
    /// only the plain text, and an image at its actual size.
    func testClipboardHistoryDetails() throws {
        let text = """
        Ship the launch checklist before Friday.
        - Confirm the release notes with the team
        - Book the room for the demo
        """
        let details: [(name: String, title: String, detail: ClipboardHistoryDetail)] = [
            ("text", "Ship the launch checklist", .text(text, dropsOtherFormats: true)),
            ("image", "Image", .image(try Self.clipboardImageData())),
            ("image-large", "Image", .image(try Self.clipboardImageData(width: 1000, height: 640))),
        ]
        for detail in details {
            try eachAppearance { appearance in
                let window = ClipboardHistoryDetailWindow(.init(
                    title: detail.title, application: detail.name == "text" ? "Notes" : "Screenshot",
                    source: detail.name == "text" ? "Notes" : "Screenshot", detail: detail.detail,
                    actions: .init(restoreOriginal: { _ in }, restoreText: { _, _ in }, save: { $2(nil) })),
                    stepper: .init(canStep: { $0 > 0 }, step: { _ in }))
                window.present()
                defer { window.close() }
                if detail.name == "text" { restore(try XCTUnwrap(window.window), contentSize: NSSize(width: 492, height: 340)) }
                try write(try XCTUnwrap(window.window?.contentView), "clipboard-history-detail-\(detail.name)-\(appearance)")
            }
        }
    }

    /// Copies of every kind Clipboard History shows: long text, an image, two
    /// files in one copy, rich text with its other formats, a link, code and
    /// other data. Copied as the board is drawn: Clipboard History measures
    /// ages from the start of the current minute, so every age reads "Just
    /// now" even when the drawing crosses into the next minute.
    private static func clipboardSnapshot(state: String,
                                          entries: [[String: Any]]? = nil) throws -> ClipboardHistorySnapshot {
        let copiedAt = Date().timeIntervalSinceReferenceDate
        func entry(_ index: Int, _ type: String, _ text: String, app: String = "Notes",
                   bundle: String = "com.apple.Notes", extra: [String: Any] = [:]) -> [String: Any] {
            var value: [String: Any] = [
                "id": String(format: "00000000-0000-0000-0000-%012d", index), "text": text, "contentType": type,
                "sourceApplicationName": app, "sourceBundleIdentifier": bundle, "copiedAt": copiedAt,
            ]
            value.merge(extra) { _, new in new }
            return value
        }
        let thumbnail = try clipboardImageData(type: .jpeg).base64EncodedString()
        let files = "00000000-0000-0000-0001-000000000002"
        let message = "00000000-0000-0000-0001-000000000001"
        let all = [
            entry(1, "text", "Ship the launch checklist before Friday. Confirm the release notes with the team, book the room for the demo and send the invitations.",
                  extra: ["byteCount": 1_500, "format": "public.utf8-plain-text"]),
            entry(2, "image", "Image", app: "Preview", bundle: "com.apple.Preview", extra: [
                "byteCount": 2_400_000, "format": "public.png",
                "imagePreview": ["pixelWidth": 1920, "pixelHeight": 1280, "thumbnail": thumbnail]]),
            entry(3, "file_reference", "Proposal.pdf", app: "Finder", bundle: "com.apple.finder", extra: [
                "copyID": files, "itemIndex": 0,
                "fileReference": ["name": "Proposal.pdf", "typeIdentifier": "com.adobe.pdf", "byteCount": 450_000, "previewIcon": "doc"]]),
            entry(4, "file_reference", "Notes.txt", app: "Finder", bundle: "com.apple.finder", extra: [
                "copyID": files, "itemIndex": 1,
                "fileReference": ["name": "Notes.txt", "typeIdentifier": "public.plain-text", "byteCount": 2_048, "previewIcon": "doc"]]),
            entry(5, "rich_text", "A bold message", app: "Mail", bundle: "com.apple.mail", extra: [
                "byteCount": 3_400, "format": "public.rtf", "copyID": message, "itemIndex": 0,
                "richTextPreview": ["source": #"{\rtf1 A \b bold\b0  message}"#, "runs": [
                    ["text": "A ", "bold": false, "italic": false, "underline": false],
                    ["text": "bold", "bold": true, "italic": false, "underline": false],
                    ["text": " message", "bold": false, "italic": false, "underline": false]]]]),
            entry(6, "text", "A bold message", app: "Mail", bundle: "com.apple.mail", extra: [
                "byteCount": 14, "format": "public.utf8-plain-text", "copyID": message, "itemIndex": 0]),
            entry(7, "url", "https://developer.apple.com/documentation", app: "Safari", bundle: "com.apple.Safari",
                  extra: ["byteCount": 41, "format": "public.utf8-plain-text"]),
            entry(8, "text", "let answer = 42", app: "Xcode", bundle: "com.apple.dt.Xcode",
                  extra: ["byteCount": 15, "format": "public.utf8-plain-text"]),
            entry(9, "binary", "Binary content", app: "Keynote", bundle: "com.apple.iWork.Keynote",
                  extra: ["byteCount": 4_200_000, "format": "com.example.embedded-data"]),
        ]
        return try JSONDecoder().decode(ClipboardHistorySnapshot.self, from: JSONSerialization.data(
            withJSONObject: ["state": state, "entries": entries ?? all]))
    }

    /// A 96 × 64 gradient, as a PNG for a detail or a JPEG for a thumbnail.
    private static func clipboardImageData(type: NSBitmapImageRep.FileType = .png, width: Int = 96, height: Int = 64) throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                                    samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
                                                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let pixels = try XCTUnwrap(bitmap.bitmapData)
        for y in 0..<height {
            for x in 0..<width {
                let pixel = pixels + y * bitmap.bytesPerRow + x * 3
                (pixel[0], pixel[1], pixel[2]) = (UInt8(x * 255 / (width - 1)), 140, UInt8(y * 255 / (height - 1)))
            }
        }
        return try XCTUnwrap(bitmap.representation(using: type, properties: type == .jpeg ? [.compressionFactor: 0.65] : [:]))
    }

    // MARK: - Foundations

    func testFoundations() throws {
        try eachAppearance { appearance in
            let board = FoundationsBoard()
            let first = HostTitleBar(title: "Clipboard History", closeLabel: "Close")
            first.subtitle = "Say hello"
            first.pin = .init(isPinned: false, label: "Pin", help: "Pin")
            let second = HostTitleBar(title: "Emoji", closeLabel: "Close")
            second.pin = .init(isPinned: true, label: "Unpin", help: "Unpin")
            let panel = HostGlassContainer(glass: .panel)
            let panelHeight = first.intrinsicContentSize.height + second.intrinsicContentSize.height + 24
            panel.frame = NSRect(x: 60, y: 40, width: 440, height: panelHeight)
            board.addSubview(panel)
            var titleY: CGFloat = 0
            for title in [first, second] {
                title.translatesAutoresizingMaskIntoConstraints = false
                panel.contentView.addSubview(title)
                let height = title.intrinsicContentSize.height
                NSLayoutConstraint.activate([
                    title.leadingAnchor.constraint(equalTo: panel.contentView.leadingAnchor),
                    title.trailingAnchor.constraint(equalTo: panel.contentView.trailingAnchor),
                    title.topAnchor.constraint(equalTo: panel.contentView.topAnchor, constant: titleY),
                    title.heightAnchor.constraint(equalToConstant: height)
                ])
                titleY += height
            }
            let buttons = [
                HostCapsuleButton(title: "Cancel", action: {}),
                HostCapsuleButton(title: "Upgrade", role: .accent, action: {}),
                HostCapsuleButton(title: "Clear History", role: .destructive, action: {})
            ]
            let buttonRowWidth = buttons.reduce(CGFloat(20)) { $0 + $1.intrinsicContentSize.width }
            var buttonX = ((560 - buttonRowWidth) / 2).rounded()
            let buttonY = panel.frame.maxY + 16
            for button in buttons {
                let size = button.intrinsicContentSize
                button.frame = NSRect(origin: NSPoint(x: buttonX, y: buttonY), size: size)
                board.addSubview(button)
                buttonX += size.width + 10
            }
            let toast = HostToastChip(text: "Copied")
            let toastSize = toast.intrinsicContentSize
            toast.frame = NSRect(origin: NSPoint(x: (560 - toastSize.width) / 2, y: buttonY + HostStyle.buttonHeight + 16),
                                 size: toastSize)
            board.addSubview(toast)

            let card = HostCard()
            let label = HostLabel("Launch at Login")
            label.translatesAutoresizingMaskIntoConstraints = false
            card.contentView.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor),
                label.trailingAnchor.constraint(lessThanOrEqualTo: card.contentView.trailingAnchor),
                label.topAnchor.constraint(equalTo: card.contentView.topAnchor),
                label.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor)
            ])
            card.frame = NSRect(x: 40, y: toast.frame.maxY + 16, width: 480, height: card.fittingSize.height)
            board.addSubview(card)
            board.frame.size = NSSize(width: 560, height: card.frame.maxY + 40)
            let window = HostWindow(contentRect: board.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = board
            defer { window.close() }
            try write(board, "foundations-\(appearance)")
        }
    }

    /// The Runtime Mode Menu as it opens: its own panel over a busy desktop
    /// (a document, a picture, colour), the first Slot raised, with the glass
    /// behind the keys. The panel alone, and the screen there with the
    /// desktop seen through the glass, captured from the window server.
    func testRuntimeMenuPanelOnScreen() throws {
        guard Self.capturesOnScreen else { throw XCTSkip("Needs SPINNET_UI_SNAPSHOT_ONSCREEN=1") }
        let slots = try Self.sampleItems()
        try eachAppearance { appearance in
            let menu = MenuPresentationController(items: slots)
            defer { menu.dismiss() }
            let screen = try XCTUnwrap(NSScreen.main)
            menu.open(at: CGPoint(x: screen.frame.midX, y: screen.frame.midY))
            let panel = try XCTUnwrap(NSApp.windows.first { $0.level == .popUpMenu && $0.isVisible })
            let desk = HostWindow(contentRect: panel.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            desk.isReleasedWhenClosed = false
            desk.level = .floating
            desk.contentView = SnapshotDeskView(frame: NSRect(origin: .zero, size: panel.frame.size), dark: appearance == "dark")
            desk.orderFrontRegardless()
            defer { desk.close() }
            if let view = Self.subviews(of: panel.contentView).compactMap({ $0 as? RadialMenuView }).first {
                let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
                view.updateRuntimeSelection(at: CGPoint(x: center.x, y: center.y + view.geometryLayout.itemCenterRadius))
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            let image = try captureOnScreen(panel)
            try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                .write(to: directory.appendingPathComponent("menu-runtime-panel-\(appearance).png"))
            let composite = try captureScreen(panel.frame)
            try XCTUnwrap(NSBitmapImageRep(cgImage: composite).representation(using: .png, properties: [:]))
                .write(to: directory.appendingPathComponent("menu-runtime-panel-over-desk-\(appearance).png"))
            // The Hub's glass tinted from installed Apps' icons.
            guard let view = Self.subviews(of: panel.contentView).compactMap({ $0 as? RadialMenuView }).first else { return }
            for bundleID in ["com.apple.Terminal", "com.apple.Safari", "com.apple.Notes"] {
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { continue }
                let app = CurrentApp(identity: RunningAppIdentity(processIdentifier: 1, bundleIdentifier: bundleID,
                                                                  launchDate: Date(), name: bundleID),
                                     bundleURL: url)
                view.showCurrentApp(app, icon: NSWorkspace.shared.icon(forFile: url.path))
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
                let tinted = try captureScreen(panel.frame)
                try XCTUnwrap(NSBitmapImageRep(cgImage: tinted).representation(using: .png, properties: [:]))
                    .write(to: directory.appendingPathComponent("menu-runtime-panel-over-desk-\(bundleID)-\(appearance).png"))
            }
        }
        // The Alternate Ring open off the first Slot, its keys on the glass
        // beyond the rim, the second Alternate Action selected.
        try eachAppearance { appearance in
            let menu = MenuPresentationController(items: slots, alternateActionMode: .alternateRing)
            defer { menu.dismiss() }
            let screen = try XCTUnwrap(NSScreen.main)
            menu.open(at: CGPoint(x: screen.frame.midX, y: screen.frame.midY))
            let panel = try XCTUnwrap(NSApp.windows.first { $0.level == .popUpMenu && $0.isVisible })
            let desk = HostWindow(contentRect: panel.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            desk.isReleasedWhenClosed = false
            desk.level = .floating
            desk.contentView = SnapshotDeskView(frame: NSRect(origin: .zero, size: panel.frame.size), dark: appearance == "dark")
            desk.orderFrontRegardless()
            defer { desk.close() }
            let view = try XCTUnwrap(Self.subviews(of: panel.contentView).compactMap { $0 as? RadialMenuView }.first)
            let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            view.updateRuntimeSelection(at: CGPoint(x: center.x, y: center.y + view.geometryLayout.itemCenterRadius))
            let ring = try XCTUnwrap(view.geometryLayout.alternateRing(itemIndex: 0, actionCount: 2))
            view.updateRuntimeSelection(at: ring.actionCenter(index: 1, center: center))
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            let composite = try captureScreen(panel.frame)
            try XCTUnwrap(NSBitmapImageRep(cgImage: composite).representation(using: .png, properties: [:]))
                .write(to: directory.appendingPathComponent("menu-runtime-alternate-ring-over-desk-\(appearance).png"))
        }
    }

    private static func subviews(of view: NSView?) -> [NSView] {
        guard let view else { return [] }
        return [view] + view.subviews.flatMap { subviews(of: $0) }
    }

    /// Whatever the screen shows in `rect` (AppKit screen coordinates), in sRGB.
    private func captureScreen(_ rect: NSRect) throws -> CGImage {
        let top = try XCTUnwrap(NSScreen.screens.first).frame.maxY
        let area = CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
        let captured = try XCTUnwrap(CGWindowListCreateImage(area, .optionOnScreenOnly, kCGNullWindowID, [.bestResolution]))
        let srgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: captured.width, height: captured.height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: srgb,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(captured, in: CGRect(x: 0, y: 0, width: captured.width, height: captured.height))
        return try XCTUnwrap(context.makeImage())
    }

    func testAlternateRing() throws {
        let slots = try Self.sampleItems()
        try eachAppearance { appearance in
            let view = RadialMenuView(slots: slots)
            view.alternateActionMode = .alternateRing
            let wallpaper = Self.wallpaper(size: view.bounds.size, dark: appearance == "dark")
            wallpaper.addSubview(view)
            let window = HostWindow(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = wallpaper
            defer { window.close() }
            let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            view.updateRuntimeSelection(at: CGPoint(x: center.x, y: center.y + view.geometryLayout.itemCenterRadius))
            let ring = try XCTUnwrap(view.geometryLayout.alternateRing(itemIndex: 0, actionCount: 2))
            let target = ring.actionCenter(index: 1, center: center)
            view.updateRuntimeSelection(at: target)
            try write(wallpaper, "menu-alternate-ring-\(appearance)")
        }
    }

    /// A busy desktop for the glass to see: a sky, a document window with
    /// text, a striped picture and a row of colour.
    private final class SnapshotDeskView: NSView {
        let dark: Bool

        init(frame: NSRect, dark: Bool) {
            self.dark = dark
            super.init(frame: frame)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            let sky = dark ? [NSColor(srgbRed: 0.04, green: 0.08, blue: 0.19, alpha: 1), NSColor(srgbRed: 0.29, green: 0.17, blue: 0.28, alpha: 1)]
                : [NSColor(srgbRed: 0.56, green: 0.77, blue: 1, alpha: 1), NSColor(srgbRed: 0.98, green: 0.85, blue: 0.63, alpha: 1)]
            NSGradient(starting: sky[0], ending: sky[1])?.draw(in: bounds, angle: 90)
            let w = bounds.width, h = bounds.height
            let page = NSRect(x: w * 0.06, y: h * 0.07, width: w * 0.58, height: h * 0.66)
            (dark ? NSColor(srgbRed: 0.12, green: 0.12, blue: 0.15, alpha: 1) : .white).setFill()
            NSBezierPath(roundedRect: page, xRadius: 14, yRadius: 14).fill()
            let ink = dark ? NSColor(white: 0.92, alpha: 1) : NSColor(white: 0.1, alpha: 1)
            NSAttributedString(string: "Liquid Glass 液态玻璃", attributes: [.font: NSFont.boldSystemFont(ofSize: 22), .foregroundColor: ink])
                .draw(at: NSPoint(x: page.minX + 18, y: page.minY + 18))
            let line = "The pane bends what lies behind it, most of all along its rim. 玻璃会折射它下面的内容。"
            for row in 0..<12 {
                NSAttributedString(string: line, attributes: [.font: NSFont.systemFont(ofSize: 15),
                                                               .foregroundColor: row % 4 == 3 ? NSColor.systemBlue : ink])
                    .draw(in: NSRect(x: page.minX + 18, y: page.minY + 60 + CGFloat(row) * 24, width: page.width - 36, height: 22))
            }
            let picture = NSRect(x: w * 0.6, y: h * 0.45, width: w * 0.34, height: h * 0.42)
            NSGradient(colors: [.systemRed, .systemYellow, .systemGreen, .systemBlue])?.draw(in: picture, angle: -30)
            NSColor(white: 0.1, alpha: 0.55).setFill()
            for stripe in 0..<7 { NSRect(x: picture.minX + CGFloat(stripe) * picture.width / 7, y: picture.minY, width: 9, height: picture.height).fill() }
            NSColor.white.withAlphaComponent(0.8).setStroke()
            for ring in 0..<4 {
                let r = 24 + CGFloat(ring) * 22
                let circle = NSBezierPath(ovalIn: NSRect(x: picture.midX - r, y: picture.midY - r, width: r * 2, height: r * 2))
                circle.lineWidth = 7
                circle.stroke()
            }
            for (index, colour) in [NSColor.systemPurple, .systemOrange, .systemTeal, .systemPink, .systemIndigo, .systemMint].enumerated() {
                colour.setFill()
                NSBezierPath(roundedRect: NSRect(x: w * 0.12 + CGFloat(index) * 74, y: h * 0.84, width: 56, height: 56), xRadius: 13, yRadius: 13).fill()
            }
        }
    }

    func testHubWithInstalledAppIcons() throws {
        let slots = try Self.sampleItems()
        for bundleID in ["com.apple.Safari", "com.apple.Terminal", "com.apple.Notes", "com.apple.dt.Xcode", "com.google.Chrome", "com.apple.finder"] {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { continue }
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            let app = CurrentApp(identity: RunningAppIdentity(processIdentifier: 1, bundleIdentifier: bundleID,
                                                              launchDate: Date(), name: bundleID),
                                 bundleURL: url)
            NSApp.appearance = NSAppearance(named: .aqua)
            let view = RadialMenuView(slots: slots)
            view.showCurrentApp(app, icon: icon)
            let wallpaper = Self.wallpaper(size: view.bounds.size, dark: false)
            wallpaper.addSubview(view)
            let window = HostWindow(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = wallpaper
            defer { window.close() }
            try write(wallpaper, "menu-hub-\(bundleID)")
        }
    }
}

private final class FoundationsBoard: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.isDark
        let start = dark ? NSColor(srgbRed: 0.16, green: 0.2, blue: 0.33, alpha: 1)
                         : NSColor(srgbRed: 0.86, green: 0.91, blue: 1, alpha: 1)
        let end = dark ? NSColor(srgbRed: 0.07, green: 0.08, blue: 0.14, alpha: 1)
                       : NSColor(srgbRed: 0.74, green: 0.8, blue: 0.95, alpha: 1)
        NSGradient(starting: start, ending: end)?
            .draw(from: .zero, to: NSPoint(x: 0, y: bounds.height), options: [])
    }
}

// MARK: - Plugin UI boards

/// The examples of the Plugin UI canvas, built from Plugin API data in
/// `Tests/Fixtures/PluginUIBoards` and drawn in the real panel, so each
/// board can be set beside what the Host draws for the same content.
extension UISnapshotTests {
    private static var boardFixtures: URL {
        TestRepository.tests.appendingPathComponent("Fixtures/PluginUIBoards", isDirectory: true)
    }

    private static func boardExamples(_ file: String) throws -> [String: JSONValue] {
        let value = try JSONDecoder().decode(JSONValue.self,
                                             from: Data(contentsOf: boardFixtures.appendingPathComponent(file)))
        guard case .object(let examples) = value else { return [:] }
        return examples
    }

    func testPluginUIBoardPages() throws {
        let pages = try Self.boardExamples("pages.json")
        let only = ProcessInfo.processInfo.environment["SPINNET_UI_SNAPSHOT_ONLY"]
        for name in pages.keys.sorted() where only.map({ name.hasPrefix($0) }) ?? true {
            let page = try XCTUnwrap(pages[name])
            let appearances = name.hasPrefix("dark-") ? [Self.appearances[1]] : Self.appearances
            for (appearance, look) in appearances {
                NSApp.appearance = NSAppearance(named: look)
                let activities = HostActivities()
                if name == "activity-list" {
                    _ = try activities.register(owner: PageHarness.pluginID, pluginName: "Keep Awake", kind: "keep_awake",
                                                status: "Until stopped", stop: {})
                    _ = try activities.register(owner: PageHarness.pluginID, pluginName: "Keep Awake for 30 Minutes",
                                                kind: "keep_awake", status: "Running",
                                                expiresAt: Date().addingTimeInterval(1450), remainingSeconds: { 1450 },
                                                stop: {})
                }
                let harness = try PageHarness(images: BoardImages(), activities: activities)
                try harness.open(page)
                let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
                let window = PluginViewPanelWindow(pageModel: model)
                defer { window.close() }
                // PluginViewWindows turns the activity list on when it shows
                // the panel; this window is the test's own.
                model.setActivityListVisible(true)
                show(window)
                try write(try XCTUnwrap(window.contentView), "plugin-ui-\(name)-\(appearance)")
            }
        }
    }

    /// The Plugin sheet board: a Plugin with settings in both parts, one
    /// without, and one whose update asks for more.
    /// A Plugin's details in the Library's column: installed, not installed,
    /// and what cannot be read yet.
    func testPluginDetails() throws {
        let official = try OfficialPluginFixtures.all()
        func details(_ name: String, installed: Bool) throws -> PluginDetails {
            let package = try XCTUnwrap(official.first { $0.manifest.name == name }), manifest = package.manifest
            return PluginDetails(
                name: name, subtitle: installed ? "\(manifest.version), used in Slots 3 and 6" : manifest.version,
                explanation: PluginDetails.explanation(of: manifest.id, manifest: manifest),
                icon: MenuItemIcon(manifest: manifest, packageRoot: package.rootURL),
                contents: .known(manifest, packageRoot: package.rootURL),
                addedHosts: installed && manifest.capabilities.contains(.contactHTTPS) ? ["self.example.org"] : [],
                releaseNotes: installed ? nil : "Translate Selection sends the selected text to Bob and shows the result in Bob’s window.",
                releaseURL: installed ? nil : URL(string: "https://github.com/vulpsecula/SpinnetPlugins"),
                facts: (installed ? [] : [.init(title: "Released", value: "3 December 2026"), .init(title: "Size", value: "42 KB")])
                    + [.init(title: "Source", value: "vulpsecula/SpinnetPlugins"), .init(title: "Identifier", value: manifest.id.rawValue)])
        }
        func column(_ details: PluginDetails, _ control: NSView) -> NSView {
            let view = PluginDetailsView()
            view.show(details, control: control)
            view.frame = NSRect(x: 0, y: 0, width: 392, height: view.measure(width: 392).height)
            return view
        }
        /// The way back over the details, as the column shows them.
        func page(_ details: NSView, from tab: PluginLibraryPresentation.Tab) -> NSView {
            let navigation = PluginDetailsNavigationView(back: {}), page = NSView()
            navigation.update(tab: tab)
            let top = HostStyle.Settings.Control.sm + HostStyle.Settings.Space.s4
            page.frame = NSRect(x: 0, y: 0, width: 392, height: details.frame.height + top)
            navigation.frame = NSRect(x: 0, y: page.frame.height - HostStyle.Settings.Control.sm, width: 392, height: HostStyle.Settings.Control.sm)
            page.addSubview(navigation)
            page.addSubview(details)
            return page
        }
        let published = PublishedPlugin(id: PluginID("com.spinnet.bob"), releaseTitle: "Bob", version: "1.1.0")
        try eachAppearance { appearance in
            let more = { PluginLibraryToolButton(icon: .ellipsis, label: "More", size: HostStyle.Settings.Control.sm) }
            try writeInWindow(page(column(try details("Homebrew", installed: true), more()), from: .library), "details-installed-\(appearance)")
            try writeInWindow(page(column(try details("Bob", installed: false),
                             MarketplaceInstallControl.make(plugin: published, state: .available, prominent: true) {}), from: .marketplace),
                      "details-published-\(appearance)")
            for (name, contents) in [("reading", PluginDetails.Contents.reading), ("failed", .failed), ("unavailable", .unavailable)] {
                let bob = try details("Bob", installed: false)
                try writeInWindow(column(PluginDetails(name: bob.name, subtitle: bob.subtitle, explanation: bob.explanation, icon: nil,
                                                       contents: contents, facts: bob.facts),
                                 MarketplaceInstallControl.make(plugin: published, state: .available, prominent: true) {}),
                          "details-\(name)-\(appearance)")
            }
        }
    }

    /// The one sheet that asks before an install and before updates that ask
    /// for more, as the board draws its four cases.
    func testInstallAndUpdateSheets() throws {
        let official = try OfficialPluginFixtures.all()
        let translator = try PluginManifestLoader.load(packageAt: TestRepository.root
            .appendingPathComponent("Tests/Fixtures/HostPlugins/Translator.spinnetplugin", isDirectory: true))
        func named(_ name: String) throws -> PluginPackage { try XCTUnwrap(official.first { $0.manifest.name == name }) }
        func installing(_ package: PluginPackage, missing: Bool = false) throws -> PluginReviewSheetViewController {
            let manifest = package.manifest
            let app = manifest.scope(for: .controlExternalApp)?.externalApps.first
            let pending = PendingPluginInstallation(source: package.rootURL, review: .init(
                manifest: manifest, requestedAccess: manifest.capabilities,
                prerequisites: missing ? [.init(kind: .externalApp(bundleID: app?.bundleID ?? "", displayName: app?.displayName ?? ""),
                                                commandIDs: manifest.commands.map(\.id), isSatisfied: false)] : []),
                installationSource: .github(try PluginUpdateSource(github: OfficialPlugin.repository)))
            return PluginReviewSheetViewController(installations: [pending], onCancel: {}, onInstall: {})
        }
        /// An update from a version that did not ask for `new`.
        func update(_ package: PluginPackage, from version: String, new: [PluginCapability]) throws -> PluginUpdatesModel.Confirmation.Item {
            let manifest = package.manifest
            let installed = try PluginManifest(id: manifest.id, name: manifest.name, version: version,
                                               commands: manifest.commands.filter { $0.execution == .javascript })
            return .init(installed: InstalledPlugin(installed), offer: .init(tag: "v", manifest: manifest,
                review: .init(manifest: manifest, requestedAccess: new), packageURL: package.rootURL))
        }
        func updating(_ items: PluginUpdatesModel.Confirmation.Item...) -> PluginReviewSheetViewController {
            PluginReviewSheetViewController(confirmation: .init(items: items), onDecline: {}, onUpdate: {})
        }
        try eachAppearance { appearance in
            try writeSheet(try installing(translator), "install-translator-\(appearance)")
            try writeSheet(try installing(named("Bob"), missing: true), "install-bob-\(appearance)")
            let homebrew = try update(named("Homebrew"), from: "2.5.0", new: [.runReviewedToolTasks])
            try writeSheet(updating(homebrew), "update-homebrew-\(appearance)")
            try writeSheet(updating(homebrew, try update(translator, from: "2.1.0", new: [.contactHTTPS]),
                                    try update(named("Bob"), from: "1.1.0", new: [])), "update-several-\(appearance)")
        }
    }

    func testPluginSheets() throws {
        func sheet(_ package: PluginPackage, _ change: (inout PluginSettingsSheetViewController.Contents) -> Void = { _ in },
                   grants: PluginCapabilityGrantStore = .init()) throws -> PluginSettingsSheetViewController {
            let manifest = package.manifest
            var contents = PluginSettingsSheetViewController.Contents(
                icon: MenuItemIcon(manifest: manifest, packageRoot: package.rootURL), usedSlots: "Slots 3 and 6")
            contents.data = PluginDataManagementModel(manifests: { [manifest] }, refused: { [] })
            contents.data?.runInBackground = { $0() }
            contents.data?.deliver = { $0() }
            contents.data?.keptData = { _ in PluginKeptData(hasSettings: true, credentialCount: 1, bytes: 48_000) }
            if manifest.hasSettings {
                let store = try PluginSettingsStore(fileURL: FileManager.default.temporaryDirectory
                    .appendingPathComponent("SpinnetBoard-\(UUID().uuidString).json"))
                let credentials = InMemoryPluginCredentialStore()
                try? credentials.setSecret("deepl-secret-key", for: manifest.id, reference: "deepl")
                contents.settings = PluginSettingsModel(
                    manifest: manifest, store: store, credentialStore: credentials,
                    approveConsent: { _, _ in }, consent: { HTTPSEndpointConsent(manifest: manifest, settings: $0, grantStore: grants) },
                    onSaved: {})
            }
            change(&contents)
            return PluginSettingsSheetViewController(manifest: manifest, contents: contents, onDone: {})
        }
        func granting(_ package: PluginPackage) -> PluginCapabilityGrantStore {
            let grants = PluginCapabilityGrantStore()
            grants.agree(to: package.manifest)
            return grants
        }
        let official = try OfficialPluginFixtures.all()
        let translator = try PluginManifestLoader.load(packageAt: TestRepository.root
            .appendingPathComponent("Tests/Fixtures/HostPlugins/Translator.spinnetplugin", isDirectory: true))
        try eachAppearance { appearance in
            let controller = try sheet(translator, { contents in
                guard let settings = contents.settings else { return }
                settings.setChoice("DeepL", enabled: true, for: "sources")
                settings.setChoice("OpenAI", enabled: true, for: "sources")
                settings.type("http://api-free.deepl.com", for: "deepl_endpoint")
                settings.settle("deepl_endpoint")
                settings.type("https://translate.example.com", for: "openai_endpoint")
                settings.settle("openai_endpoint")
            }, grants: granting(translator))
            try writeSheet(controller, "plugin-sheet-translator-settings-\(appearance)")
            for package in official where package.manifest.hasSettings || package.manifest.capturesScreen
                || !package.manifest.externalAppConnections.isEmpty {
                try writeSheet(try sheet(package, grants: granting(package)), "plugin-sheet-\(package.manifest.name)-\(appearance)")
            }
        }
    }

    /// The Configuration-Fields board: Action Parameters of each kind, as
    /// the Configuration Sheet draws them.
    func testPluginUIBoardConfigurationFields() throws {
        let official = TestRepository.root.appendingPathComponent("Tests/Fixtures/OfficialPlugins", isDirectory: true)
        let packages = try ["OpenApplication", "OpenFile", "OpenFolder", "RunKeyboardShortcut", "RunShortcut", "OpenURL", "Shottr"]
            .map { try PluginManifestLoader.load(packageAt: official.appendingPathComponent("\($0).spinnetplugin")) }
            + [PluginManifestLoader.load(packageAt: Self.boardFixtures.appendingPathComponent("TranslatorSettings.spinnetplugin"))]
        try eachAppearance { appearance in
            var views: [NSView] = []
            for package in packages {
                let manifest = package.manifest
                let command = try XCTUnwrap(manifest.commands.first { $0.isConfigurable } ?? manifest.commands.first)
                let registry = PluginRegistry()
                try registry.register(package)
                let inputs: [String: JSONValue] = [
                    "com.spinnet.builtin.open-application": .string("/System/Applications/Calculator.app"),
                    "com.spinnet.builtin.open-file": .string(NSHomeDirectory() + "/Documents/Reports/2026/Q4 summary for the board.pdf"),
                    "com.spinnet.builtin.open-folder": .string(NSHomeDirectory() + "/Exports"),
                    "com.spinnet.builtin.run-shortcut": .string("Morning Routine"),
                    "com.spinnet.builtin.open-url": .string("https://example.com/docs")
                ]
                var input = inputs[manifest.id.rawValue] ?? .null
                if let field = command.configurationFields.first, let key = field.key, let choice = field.choices.first {
                    input = .object([key: .string(choice)])
                }
                let action = try ActionConfiguration(id: ActionID("a"), pluginID: manifest.id, command: command, input: input)
                let editor = HostConfigurationEditor(registry: registry, configuration: try HostConfiguration(
                    actions: [action], menu: MenuConfiguration(slots: [.occupied(MenuItemConfiguration(primaryActionID: ActionID("a")))])))
                let draft = MenuItemConfigurationDraft(editor: editor, slotIndex: 0)
                let view = SlotActionParametersView(draft: draft, plugin: manifest, pluginSettings: [:],
                                                    storedSecret: { _ in "" }, onSecretChange: { _, _ in })
                views.append(view)
            }
            let stack = PluginSheetStack(views, spacing: 16, padding: 20, fillsWidth: true)
            let root = HostView()
            root.frame.size = NSSize(width: 560, height: 1400)
            stack.frame = root.bounds
            stack.autoresizingMask = [.width, .height]
            root.addSubview(stack)
            let window = HostWindow(contentRect: root.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = root
            window.setFrameOrigin(NSPoint(x: 200, y: 20))
            window.orderFrontRegardless()
            defer { window.close() }
            root.layoutSubtreeIfNeeded()
            try write(root, "plugin-ui-configuration-\(appearance)")
        }
    }

    func testPluginUIBoardViews() throws {
        let views = try Self.boardExamples("views.json")
        let fixture = Self.boardFixtures.appendingPathComponent("Translator.spinnetplugin", isDirectory: true)
        for name in views.keys.sorted() {
            let view = try XCTUnwrap(views[name])
            try eachAppearance { appearance in
                let desktop = FakeDesktop()
                desktop.frontmost = 99
                let apps = FakeApps(desktop: desktop)
                apps.focus[99] = "field 1"
                let tracker = InsertionTargetTracker(environment: apps.environment)
                let harness = try PluginViewHarness(insertionTargets: tracker, declaresHostOperations: true,
                                                    fixture: fixture)
                harness.stored = ["from": .string("auto"), "into": .string("de"), "show_original": .bool(true)]
                harness.provider.states = [
                    "deepl-delivered": .delivered("Guten Morgen, alle zusammen."),
                    "deepl-failed": .failed("The DeepL quota is used up"),
                    "deepl": .text("Guten Morgen zusammen. Die Besprechung wurde auf Freitag verschoben.")
                ]
                try harness.present(view)
                let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
                let window = PluginViewPanelWindow(model: model)
                defer { window.close() }
                show(window)
                try write(try XCTUnwrap(window.contentView), "plugin-ui-\(name)-\(appearance)")
            }
        }
    }
}

/// Pictures for the board examples, by their package path: loaded,
/// still loading, or failed.
private final class BoardImages: PluginPageImageProvider {
    var onChange: ((PluginID) -> Void)?

    func imagesPresented(_ requests: [PageImageRequest], in session: PluginViewSession) {}

    func state(of request: PageImageRequest, in session: PluginViewSession) -> PageImageState {
        guard case .resource(let path) = request.source else { return .loading }
        switch path {
        case "artwork/loading.png": return .loading
        case "artwork/large.png": return .failed("Too large")
        default: return Self.gradient(square: path == "artwork/cover.png").map { .loaded($0) } ?? .loading
        }
    }

    func retry(_ request: PageImageRequest, in session: PluginViewSession) {}
    func sessionEnded(_ session: PluginViewSession) {}

    /// The boards' artwork: blue to violet to peach, square or wide.
    private static func gradient(square: Bool) -> CGImage? {
        let size = square ? CGSize(width: 176, height: 176) : CGSize(width: 264, height: 176)
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let colors = [CGColor(srgbRed: 0.49, green: 0.64, blue: 1, alpha: 1),
                      CGColor(srgbRed: 0.69, green: 0.55, blue: 0.98, alpha: 1),
                      CGColor(srgbRed: 1, green: 0.75, blue: 0.56, alpha: 1)] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors,
                                        locations: [0, 0.6, 1]) else { return nil }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width, y: 0),
                                   options: [])
        return context.makeImage()
    }
}

private final class FlippedSnapshotView: NSView {
    override var isFlipped: Bool { true }
}
