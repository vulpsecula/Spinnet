import AppKit
import SpinnetCore
import SwiftUI
import XCTest
@testable import SpinnetHost

/// Before/after images for the Host UI rebuild (#115). Runs only with
/// `SPINNET_UI_SNAPSHOT_DIR` set, and writes one PNG per surface, appearance
/// and, for the Menu, Menu Size. The images are for people to compare: they
/// assert nothing about pixels, so restyling never fails this suite.
@MainActor
final class UISnapshotTests: XCTestCase {
    private var directory: URL!
    private var originalAppearance: NSAppearance?

    override func setUp() async throws {
        guard let path = ProcessInfo.processInfo.environment["SPINNET_UI_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set SPINNET_UI_SNAPSHOT_DIR to write the #115 snapshots")
        }
        directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        _ = NSApplication.shared
        originalAppearance = NSApp.appearance
        // The flowing stage at time zero is the boards' stage.
        FlowingStage.isFrozen = true
    }

    override func tearDown() async throws {
        FlowingStage.isFrozen = false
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

    /// Set `SPINNET_UI_SNAPSHOT_ONSCREEN=1` to show each window and capture
    /// it from the window server (a process may capture its own windows).
    private static var capturesOnScreen: Bool {
        ProcessInfo.processInfo.environment["SPINNET_UI_SNAPSHOT_ONSCREEN"] == "1"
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
        let controller = SettingsWindowController(editor: editor)
        // The Menu follows its own theme, not the window's: match the window.
        controller.model.appearance.theme = (NSApp.appearance?.isDark == true ? MenuAppearanceConfiguration.Theme.dark
                                              : MenuAppearanceConfiguration.Theme.light).rawValue
        controller.model.appearance.menuSize = MenuAppearanceConfiguration.Size.medium.rawValue
        // Spotify asks to connect first, which a snapshot cannot answer.
        for (index, id) in order.prefix(8).enumerated() where id != "com.spinnet.external.spotify" {
            _ = controller.model.menuEditor.placePreset(pluginID: id, at: index)
            // A Preset that needs setup opens its sheet; leave it unset.
            if controller.model.menuEditor.editingMenuIndex != nil { controller.model.menuEditor.cancelPresetSetup() }
        }
        controller.model.menuEditor.selectMenuItem(at: 0)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        return controller
    }

    func testSettingsBoardMenu() throws {
        try eachAppearance { appearance in
            let controller = try makeBoardController()
            defer { controller.close() }
            let view = try XCTUnwrap(controller.window?.contentView)
            controller.select(page: .menu)
            try write(view, "board-settings-menu-\(appearance)")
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
                FlowingStage.isFrozen = false
                let flowing = try makeBoardController()
                let flowingView = try XCTUnwrap(flowing.window?.contentView)
                flowing.select(page: .menu)
                try write(flowingView, "board-settings-menu-flow-a-\(appearance)")
                RunLoop.main.run(until: Date().addingTimeInterval(5))
                try write(flowingView, "board-settings-menu-flow-b-\(appearance)")
                flowing.close()
                FlowingStage.isFrozen = true
            }
            if ProcessInfo.processInfo.environment["SPINNET_UI_SNAPSHOT_SLOTS"] == "1" {
                for index in 0..<8 {
                    controller.model.menuEditor.selectMenuItem(at: index)
                    try write(view, "board-settings-menu-slot\(index)-\(appearance)")
                }
                controller.model.menuEditor.selectMenuItem(at: 0)
            }
            controller.model.pluginsPanelTab = .marketplace
            try write(view, "board-settings-menu-marketplace-\(appearance)")
            controller.model.pluginsPanelTab = .library
            controller.select(page: .appearance)
            try write(view, "board-settings-appearance-\(appearance)")
            for page in [SettingsPage.general, .privacyAndPermissions, .about] {
                controller.select(page: page)
                try write(view, "board-settings-\(page.rawValue)-\(appearance)")
            }
            // Privacy at full length, as its board draws it.
            controller.window?.setContentSize(NSSize(width: 1_280, height: 1_764))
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
            for column in [OpenMenuPanel.Column.mouse, .keyboard, .trackpad] {
                let panel = NSHostingView(rootView: OpenMenuPanel(trigger: trigger, privacy: controller.model.privacy,
                                                                  openAccessibilitySettings: {}, initiallyOpen: column)
                    .background(Color(nsColor: .windowBackgroundColor)))
                panel.frame = NSRect(origin: .zero, size: panel.fittingSize)
                let panelWindow = NSWindow(contentRect: panel.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                panelWindow.isReleasedWhenClosed = false
                panelWindow.contentView = panel
                try write(panel, "board-open-menu-\(column)-\(appearance)")
                panelWindow.close()
            }
        }
    }

    func testSettingsPages() throws {
        try eachAppearance { appearance in
            let controller = try makeController()
            defer { controller.close() }
            let view = try XCTUnwrap(controller.window?.contentView)
            for page in SettingsPage.allCases {
                controller.select(page: page)
                try write(view, "settings-\(page.rawValue)-\(appearance)")
            }
            // Privacy at full length, as on its board.
            controller.window?.setContentSize(NSSize(width: 1_360, height: 2_000))
            controller.select(page: .privacyAndPermissions)
            try write(view, "settings-privacy-full-\(appearance)")
            // The Open Menu panel, as the sidebar's foot opens it.
            for column in [OpenMenuPanel.Column.mouse, .keyboard, .trackpad] {
                let panel = NSHostingView(rootView: OpenMenuPanel(trigger: controller.model.trigger, privacy: controller.model.privacy,
                                                                  openAccessibilitySettings: {}, initiallyOpen: column))
                panel.frame = NSRect(origin: .zero, size: panel.fittingSize)
                let panelWindow = NSWindow(contentRect: panel.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                panelWindow.isReleasedWhenClosed = false
                panelWindow.contentView = panel
                try write(panel, "settings-open-menu-panel-\(column)-\(appearance)")
                panelWindow.close()
            }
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
                let window = NSWindow(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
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
            window.show(near: NSPoint(x: 600, y: 600))
            try write(try XCTUnwrap(window.contentView), "plugin-view-form-\(appearance)")
        }
    }

    // MARK: - Host Confirmation

    func testHostConfirmation() throws {
        let details = try HostConfirmationDetails(title: "Packages and Changes", summary: "3 packages",
            rows: [.init(id: "formula/node", title: "Upgrade node", detail: "22.1.0 → 22.3.0"),
                   .init(id: "formula/ripgrep", title: "Upgrade ripgrep", detail: "14.0 → 14.1"),
                   .init(id: "formula/wget", title: "Upgrade wget", detail: "1.24.4 → 1.24.5")])
        let confirmation = HostConfirmation(title: "Upgrade 3 packages?",
                                            message: "Homebrew runs as you. If macOS needs your password, it asks for it directly; Spinnet never sees it.",
                                            confirmTitle: "Upgrade", isDestructive: false, details: details)
        try eachAppearance { appearance in
            let host = NSHostingView(rootView: HostConfirmationOverlay(confirmation: confirmation, respond: { _ in })
                .frame(width: 640, height: 520))
            host.frame = NSRect(x: 0, y: 0, width: 640, height: 520)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            defer { window.close() }
            try write(host, "host-confirmation-\(appearance)")
        }
    }

    // MARK: - Clipboard History

    func testClipboardHistoryWindow() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 7))
        let texts = ["Ship the launch checklist before Friday", "https://developer.apple.com/documentation",
                     "brew upgrade node", "Meet at noon on Friday. Bring the draft."]
        for (index, text) in texts.enumerated() {
            try store.observe(changeCount: index + 1, content: .init(text: text, type: .text), sourceName: "Notes", sourceBundleID: "notes")
        }
        try eachAppearance { appearance in
            let controller = ClipboardHistoryWindow(
                pluginID: PluginID("com.example.history"), pins: PluginViewPins(defaults: nil),
                grants: PluginCapabilityGrantStore(),
                query: { offset in try store.query(dataTypes: ["text"], offset: offset) },
                restoration: { try store.restoration(copyID: $0, dataTypes: ["text"]) },
                openPrivacy: {}, openPluginSettings: {}, openIgnoredApplications: {},
                clearHistory: { $0(nil) }, deleteCopies: { $1(nil) }, notify: { _ in }, paster: ClipboardHistoryPaster())
            controller.present()
            let deadline = Date().addingTimeInterval(2)
            while controller.model.snapshot == nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            try write(try XCTUnwrap(controller.window?.contentView), "clipboard-history-\(appearance)")
            controller.close()
        }
    }

    // MARK: - Foundations

    func testFoundations() throws {
        try eachAppearance { appearance in
            let showcase = VStack(spacing: 16) {
                VStack(spacing: 0) {
                    HostTitleBar(title: "Clipboard History", subtitle: "Say hello", closeLabel: "Close", close: {},
                                 pin: .init(isPinned: false, label: "Pin", help: "Pin", toggle: {}))
                    HostTitleBar(title: "Emoji", closeLabel: "Close", close: {},
                                 pin: .init(isPinned: true, label: "Unpin", help: "Unpin", toggle: {}))
                    Color.clear.frame(height: 24)
                }
                .frame(width: 440)
                .hostGlass(.panel)
                HStack(spacing: 10) {
                    Button("Cancel") {}.buttonStyle(HostCapsuleButtonStyle())
                    Button("Upgrade") {}.buttonStyle(HostCapsuleButtonStyle(role: .accent))
                    Button("Clear History") {}.buttonStyle(HostCapsuleButtonStyle(role: .destructive))
                }
                HostToastChip(text: "Copied")
                Text("Launch at Login").hostCard()
            }
            .padding(40)
            .frame(width: 560)
            .background(LinearGradient(colors: [Color(red: 0.86, green: 0.91, blue: 1), Color(red: 0.74, green: 0.8, blue: 0.95)],
                                       startPoint: .top, endPoint: .bottom))
            let host = NSHostingView(rootView: showcase)
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            defer { window.close() }
            try write(host, "foundations-\(appearance)")
        }
    }

    /// The Runtime Mode Menu as it opens: its own panel over the desktop,
    /// with the glass behind the keys. Captured from the window server.
    func testRuntimeMenuPanelOnScreen() throws {
        guard Self.capturesOnScreen else { throw XCTSkip("Needs SPINNET_UI_SNAPSHOT_ONSCREEN=1") }
        let slots = try Self.sampleItems()
        try eachAppearance { appearance in
            let menu = MenuPresentationController(items: slots)
            defer { menu.dismiss() }
            let screen = try XCTUnwrap(NSScreen.main)
            menu.open(at: CGPoint(x: screen.frame.midX, y: screen.frame.midY))
            let panel = try XCTUnwrap(NSApp.windows.first { $0.level == .popUpMenu && $0.isVisible })
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            let image = try captureOnScreen(panel)
            try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                .write(to: directory.appendingPathComponent("menu-runtime-panel-\(appearance).png"))
        }
    }

    func testAlternateRing() throws {
        let slots = try Self.sampleItems()
        try eachAppearance { appearance in
            let view = RadialMenuView(slots: slots)
            view.alternateActionMode = .alternateRing
            let wallpaper = Self.wallpaper(size: view.bounds.size, dark: appearance == "dark")
            wallpaper.addSubview(view)
            let window = NSWindow(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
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
            let window = NSWindow(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = wallpaper
            defer { window.close() }
            try write(wallpaper, "menu-hub-\(bundleID)")
        }
    }
}
