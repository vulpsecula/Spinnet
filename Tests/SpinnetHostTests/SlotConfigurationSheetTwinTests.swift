import AppKit
import Carbon
import SpinnetCore
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class SlotConfigurationSheetTwinTests: XCTestCase {
    func testIconPicker() throws {
        let defaultIcon = MenuItemIcon(symbolName: "bolt.fill")
        for scale: CGFloat in [1, 1.5] {
            for chosen: String? in [nil, "star"] {
                let label = chosen ?? "default"
                try checkAppearance("IconPicker-\(label)-\(scale)", width: 492, scale: scale) {
                    MenuItemIconPickerView(icon: chosen, defaultIcon: defaultIcon, onChange: { _ in })
                }
            }
        }
    }

    func testShortcutEditor() throws {
        let shortcut = MenuKeyboardShortcut(
            keyCode: UInt32(kVK_ANSI_K),
            modifiers: UInt32(cmdKey | shiftKey),
            displayValue: "⇧⌘K"
        )
        for scale: CGFloat in [1, 1.5] {
            try checkAppearance("ShortcutEditor-empty-\(scale)", width: 492, scale: scale) {
                KeyboardShortcutEditorView(shortcut: nil, onChange: { _ in })
            }

            try checkAppearance("ShortcutEditor-set-\(scale)", width: 492, scale: scale) {
                KeyboardShortcutEditorView(shortcut: shortcut, onChange: { _ in })
            }

            try checkAppearance("ShortcutEditor-manual-\(scale)", width: 492, scale: scale) {
                KeyboardShortcutEditorView(shortcut: shortcut, startsWithManualChooser: true, onChange: { _ in })
            }

            let errorText = localized("Choose at least one modifier.")
            try checkAppearance("ShortcutEditor-error-\(scale)", width: 492, scale: scale) {
                KeyboardShortcutEditorView(shortcut: nil, startsWithManualChooser: true,
                                           initialError: errorText, onChange: { _ in })
            }
        }
    }

    func testServiceAndShortcutNameFields() throws {
        for scale: CGFloat in [1, 1.5] {
            for value in ["", "Look Up in Dictionary"] {
                let tag = value.isEmpty ? "empty" : "filled"
                try checkAppearance("ServiceNameField-\(tag)-\(scale)", width: 492, scale: scale) {
                    ServiceNameFieldView(value: value, onChange: { _ in })
                }
            }
            for value in ["", "Morning Routine"] {
                let tag = value.isEmpty ? "empty" : "filled"
                try checkAppearance("ShortcutNameField-\(tag)-\(scale)", width: 492, scale: scale) {
                    ShortcutNameFieldView(value: value, onChange: { _ in })
                }
            }
        }
    }

    func testAccessSummaryCollapsed() throws {
        let fixture = try SlotSheetFixtures.accessFixture()
        for scale: CGFloat in [1, 1.5] {
            try checkAppearance("AccessSummary-collapsed-\(scale)", width: 492, scale: scale) {
                MenuItemAccessSummaryView(
                    privacy: fixture.privacy,
                    manifest: fixture.manifest,
                    commandIDs: [CommandID("access.multi")],
                    inputs: [:]
                )
            }
        }
    }

    func testAccessSummaryExpanded() throws {
        let fixture = try SlotSheetFixtures.accessFixture()
        let copyFixture = try SlotSheetFixtures.copyAccessFixture()
        let screenFixture = try SlotSheetFixtures.screenRecordingAccessFixture()
        let cases: [(String, PluginManifest, PrivacyPermissionsModel, Set<CommandID>, [CommandID: JSONValue])] = [
            ("none", fixture.manifest, fixture.privacy, [CommandID("access.none")], [:]),
            ("several", fixture.manifest, fixture.privacy, [CommandID("access.multi")], [:]),
            ("with-input", copyFixture.manifest, copyFixture.privacy, [CommandID("access.copy")], [CommandID("access.copy"): .string("Fixed text")]),
            ("without-input", copyFixture.manifest, copyFixture.privacy, [CommandID("access.copy")], [CommandID("access.copy"): .null]),
            ("screen-recording", screenFixture.manifest, screenFixture.privacy, [CommandID("access.capture")], [:])
        ]
        for (name, manifest, privacy, commandIDs, inputs) in cases {
            try twinInteractive("AccessSummary-\(name)", width: 492, scale: 1) {
                MenuItemAccessSummaryView(
                    privacy: privacy,
                    manifest: manifest,
                    commandIDs: commandIDs,
                    inputs: inputs,
                    isExpanded: true
                )
            }
        }
    }

    func testDisabledSave() throws {
        let fixture = try SlotSheetFixtures.simpleSheet()
        try twinInteractive("SlotSheet-saveDisabled") {
            SlotConfigurationSheetViewController(
                editor: fixture.editor, slotIndex: 0, permissionModel: fixture.privacy, onSaved: { _ in }
            ).view
        } prepareAppKit: { root in
            let content = self.findViews(in: root, of: SlotConfigurationSheetContentView.self).first
            XCTAssertNotNil(content)
            content?.draft.primaryCommandID = CommandID("missing")
            content?.applyModelState()
            XCTAssertTrue(accessibilityDump(of: root).contains("AXButton label=\"Save\" disabled"))
        }
    }

    func testWholeSheetVariants() throws {
        // 1. One action, no parameters (with and without Plugin Settings button)
        let simple = try SlotSheetFixtures.simpleSheet()
        for scale: CGFloat in [1, 1.5] {
            try checkAppearance("SlotSheet-simple-\(scale)", scale: scale) {
                SlotConfigurationSheetViewController(
                    editor: simple.editor,
                    slotIndex: 0,
                    permissionModel: simple.privacy,
                    onSaved: { _ in },
                    onOpenPluginSettings: { _, _ in }
                ).view
            }
        }

        // 2. Plugin unavailable
        let unavailable = try SlotSheetFixtures.unavailableSheet()
        for scale: CGFloat in [1, 1.5] {
            try checkAppearance("SlotSheet-unavailable-\(scale)", scale: scale) {
                SlotConfigurationSheetViewController(
                    editor: unavailable.editor,
                    slotIndex: 0,
                    permissionModel: unavailable.privacy,
                    onSaved: { _ in }
                ).view
            }
        }

        // 3. Keyed fields (text, multiline, folder, file, credential, toggle, choice)
        let keyed = try SlotSheetFixtures.keyedFieldsSheet()
        try checkAppearance("SlotSheet-keyedFields", scale: 1) {
            SlotConfigurationSheetViewController(
                editor: keyed.editor,
                slotIndex: 0,
                permissionModel: keyed.privacy,
                onSaved: { _ in }
            ).view
        }

        // 4. Single fields (Shortcut name, Service name, keyboard shortcut)
        let singles = try SlotSheetFixtures.singleFieldsSheet()
        try checkAppearance("SlotSheet-singleFields", scale: 1) {
            SlotConfigurationSheetViewController(
                editor: singles.editor,
                slotIndex: 0,
                permissionModel: singles.privacy,
                onSaved: { _ in }
            ).view
        }

        // 5. Endpoint consent
        let consent = try SlotSheetFixtures.endpointConsentSheet()
        try checkAppearance("SlotSheet-endpointConsent", scale: 1) {
            SlotConfigurationSheetViewController(
                editor: consent.editor,
                slotIndex: 0,
                permissionModel: consent.privacy,
                onSaved: { _ in }
            ).view
        }

        // 6. Plugin Settings override rows (choice, toggle, text)
        let overrides = try SlotSheetFixtures.settingsOverrideSheet()
        try checkAppearance("SlotSheet-settingsOverrides", scale: 1) {
            SlotConfigurationSheetViewController(
                editor: overrides.editor,
                slotIndex: 0,
                permissionModel: overrides.privacy,
                onSaved: { _ in },
                pluginSettings: { _ in overrides.resolvedSettings }
            ).view
        }

        // 7. With an error (triggered by clicking Save when onSaved throws)
        struct SaveFailure: LocalizedError {
            var errorDescription: String? { "Could not save Slot configuration." }
        }
        try twinInteractive("SlotSheet-error", width: nil, scale: 1) {
            SlotConfigurationSheetViewController(
                editor: simple.editor,
                slotIndex: 0,
                permissionModel: simple.privacy,
                onSaved: { _ in throw SaveFailure() }
            ).view
        } prepareAppKit: { root in
            self.clickButton("Save", in: root)
        }
    }

    // MARK: Interactive twin helper

    private func twinInteractive(
        _ name: String,
        width: CGFloat? = nil,
        scale: CGFloat = 1,
        margin: CGFloat = 8,
        appKit: () -> NSView,
        prepareAppKit: (NSView) -> Void = { _ in }
    ) throws {
        let previousAppearance = NSApplication.shared.appearance
        defer { NSApp.appearance = previousAppearance }
        enableAccessibility()

        for appearance: NSAppearance.Name in [.aqua, .darkAqua] {
            let mode = try XCTUnwrap(NSAppearance(named: appearance))
            NSApp.appearance = mode

            let nativeView = appKit()
            nativeView.updateHostEnvironment { $0.textScale = scale }
            let candidateWindow = makeWindow(appearance: mode)
            defer { candidateWindow.close() }
            let backdrop = BackdropView()
            backdrop.frame = NSRect(x: 0, y: 0, width: 600, height: 700)
            candidateWindow.contentView?.addSubview(backdrop)
            let holder = NSView()
            if let width {
                backdrop.addSubview(holder)
                Self.embed(nativeView, in: holder, fillWidth: true)
                holder.frame.size.width = width
                holder.widthAnchor.constraint(equalToConstant: width).isActive = true
                backdrop.layoutSubtreeIfNeeded()
                prepareAppKit(nativeView)
                drainRunLoop()
                backdrop.layoutSubtreeIfNeeded()
            } else {
                backdrop.addSubview(nativeView)
                nativeView.frame = NSRect(origin: .zero, size: nativeView.fittingSize)
                nativeView.layoutSubtreeIfNeeded()
                prepareAppKit(nativeView)
                drainRunLoop()
            }

            let measured = width != nil ? holder.fittingSize : nativeView.fittingSize

            let id = "\(name)/\(appearance == .aqua ? "light" : "dark")"

            backdrop.frame = NSRect(x: 0, y: 0, width: measured.width + 2 * margin, height: measured.height + 2 * margin)
            let frame = NSRect(origin: NSPoint(x: margin, y: margin), size: measured)
            if width != nil { holder.frame = frame } else { nativeView.frame = frame }
            backdrop.needsDisplay = true
            backdrop.layoutSubtreeIfNeeded()

            XCTAssertGreaterThan(measured.width, 0, id)
            XCTAssertGreaterThan(measured.height, 0, id)
            XCTAssertFalse(accessibilityDump(of: nativeView).isEmpty, id)
        }
    }

    private func enableAccessibility() {
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }
    }

    private func makeWindow(appearance: NSAppearance) -> NSWindow {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 2000, height: 1500), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = NSView()
        return window
    }



    private func clickButton(_ title: String, in root: NSView) {
        for button in findViews(in: root, of: NSButton.self) where button.title == title {
            button.performClick(nil)
            return
        }
    }

    private func findViews<T: NSView>(in root: NSView, of type: T.Type) -> [T] {
        var result: [T] = []
        if let match = root as? T { result.append(match) }
        for subview in root.subviews { result.append(contentsOf: findViews(in: subview, of: type)) }
        return result
    }

    private func drainRunLoop() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.45))
    }

    private final class BackdropView: NSView {
        override var isFlipped: Bool { true }
        override func draw(_ dirtyRect: NSRect) {
            HostStyle.rgb(effectiveAppearance.isDark ? 0x292B30 : 0xE5EAF4).setFill()
            bounds.fill()
        }
    }
}

@MainActor
enum SlotSheetFixtures {
    static func defaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: "SlotSheet-\(UUID())"))
    }

    static func privacy(
        _ manifests: [PluginManifest],
        grants: PluginCapabilityGrantStore = .init(),
        screenRecording: Bool = true
    ) throws -> PrivacyPermissionsModel {
        PrivacyPermissionsModel(
            grantStore: grants,
            manifests: { manifests },
            accessibilityPermissionCheck: { true },
            defaults: try defaults(),
            screenRecordingPermissionCheck: { screenRecording }
        )
    }

    static func simpleSheet() throws -> (editor: HostConfigurationEditor, privacy: PrivacyPermissionsModel) {
        let manifest = try PluginManifest(
            id: PluginID("com.example.simple"),
            name: "Simple Plugin",
            version: "1.0.0",
            icon: .symbol("sparkles"),
            commands: [
                CommandDeclaration(
                    id: CommandID("simple.run"),
                    title: "Run Task",
                    execution: .javascript,
                    isConfigurable: false,
                    script: "run.js",
                    explanation: "Runs the simple task immediately."
                )
            ],
            preset: MenuItemPresetDeclaration(readiness: .readyToUse, isConfigurable: false)
        )
        let registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/simple.spinnetplugin"), manifest: manifest))
        let action = try ActionConfiguration(id: ActionID("run"), pluginID: manifest.id, command: manifest.commands[0], input: .null)
        let configuration = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(items: [try MenuItemConfiguration(primaryActionID: action.id)])
        )
        return (HostConfigurationEditor(registry: registry, configuration: configuration), try privacy([manifest]))
    }

    static func unavailableSheet() throws -> (editor: HostConfigurationEditor, privacy: PrivacyPermissionsModel) {
        let manifest = try PluginManifest(
            id: PluginID("com.example.gone"),
            name: "Gone Plugin",
            version: "1.0.0",
            commands: [
                CommandDeclaration(id: CommandID("gone.run"), title: "Run", execution: .javascript,
                                   isConfigurable: false, script: "run.js")
            ]
        )
        let registry = PluginRegistry()
        let action = try ActionConfiguration(id: ActionID("gone"), pluginID: manifest.id, command: manifest.commands[0], input: .null)
        let configuration = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(items: [try MenuItemConfiguration(primaryActionID: action.id)])
        )
        return (HostConfigurationEditor(registry: registry, configuration: configuration), try privacy([]))
    }

    static func accessFixture() throws -> (manifest: PluginManifest, privacy: PrivacyPermissionsModel) {
        let noneCommand = CommandDeclaration(
            id: CommandID("access.none"), title: "No Access", execution: .javascript,
            isConfigurable: false, script: "none.js"
        )
        let multiCommand = CommandDeclaration(
            id: CommandID("access.multi"), title: "Multi Access", execution: .javascript,
            isConfigurable: false, script: "multi.js"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.access"),
            name: "Access Plugin",
            version: "1.0.0",
            capabilities: [.readSelectedText, .writeClipboard, .contactHTTPS],
            optionalCapabilities: [.writeClipboard],
            capabilityScopes: [
                PluginCapabilityScope(capability: .readSelectedText, commandIDs: [multiCommand.id],
                                      dataTypes: ["text"], includesExistingHostData: false, httpsHosts: [], externalApps: []),
                PluginCapabilityScope(capability: .writeClipboard, commandIDs: [multiCommand.id],
                                      dataTypes: ["text"], includesExistingHostData: false, httpsHosts: [], externalApps: []),
                PluginCapabilityScope(capability: .contactHTTPS, commandIDs: [multiCommand.id],
                                      dataTypes: ["text"], includesExistingHostData: false, httpsHosts: ["api.example.com"], externalApps: [])
            ],
            commands: [noneCommand, multiCommand]
        )
        let grants = PluginCapabilityGrantStore()
        grants.setDecision(.granted, for: manifest.id, pluginVersion: manifest.version, capability: .readSelectedText,
                           scope: manifest.scope(for: .readSelectedText))
        let privacy = try privacy([manifest], grants: grants)
        return (manifest, privacy)
    }

    static func copyAccessFixture() throws -> (manifest: PluginManifest, privacy: PrivacyPermissionsModel) {
        let copyCommand = CommandDeclaration(
            id: CommandID("access.copy"), title: "Copy Text", hostCommand: .copyText
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.copyaccess"),
            name: "Copy Plugin",
            version: "1.0.0",
            capabilities: [.readSelectedText, .writeClipboard],
            capabilityScopes: [
                PluginCapabilityScope(capability: .writeClipboard, commandIDs: [copyCommand.id],
                                      dataTypes: ["text"], includesExistingHostData: false, httpsHosts: [], externalApps: [])
            ],
            commands: [copyCommand]
        )
        let grants = PluginCapabilityGrantStore()
        grants.setDecision(.granted, for: manifest.id, pluginVersion: manifest.version, capability: .writeClipboard,
                           scope: manifest.scope(for: .writeClipboard))
        let privacy = try privacy([manifest], grants: grants)
        return (manifest, privacy)
    }

    static func screenRecordingAccessFixture() throws -> (manifest: PluginManifest, privacy: PrivacyPermissionsModel) {
        let captureCommand = CommandDeclaration(
            id: CommandID("access.capture"), title: "Capture Area",
            isConfigurable: false, hostCommand: .captureArea
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.captureaccess"),
            name: "Capture Plugin",
            version: "1.0.0",
            capabilities: [.captureScreen],
            capabilityScopes: [
                PluginCapabilityScope(capability: .captureScreen, commandIDs: [captureCommand.id],
                                      dataTypes: [], includesExistingHostData: false, httpsHosts: [], externalApps: [])
            ],
            commands: [captureCommand]
        )
        let privacy = try privacy([manifest], screenRecording: false)
        return (manifest, privacy)
    }

    static func keyedFieldsSheet() throws -> (editor: HostConfigurationEditor, privacy: PrivacyPermissionsModel) {
        let command = CommandDeclaration(
            id: CommandID("keyed.run"),
            title: "Configure All",
            execution: .javascript,
            isConfigurable: true,
            script: "run.js",
            explanation: "Supports every keyed field kind.",
            configurationFields: [
                .init(kind: .text, title: "Label", placeholder: "Enter text", key: "label"),
                .init(kind: .multilineText, title: "Notes", placeholder: "Add notes", key: "notes"),
                .init(kind: .folder, title: "Folder", key: "folder"),
                .init(kind: .file, title: "File", key: "file"),
                .init(kind: .credential, title: "API Key", placeholder: "Paste key", key: "api_key"),
                .init(kind: .toggle, title: "Verbose", key: "verbose"),
                .init(kind: .choice, title: "Mode", choices: ["Fast", "Careful"], key: "mode")
            ]
        )
        let alt = CommandDeclaration(
            id: CommandID("keyed.alt"),
            title: "Secondary",
            execution: .javascript,
            isConfigurable: false,
            script: "alt.js",
            explanation: "Optional secondary action."
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.keyed"),
            name: "Keyed Plugin",
            version: "1.0.0",
            icon: .symbol("slider.horizontal.3"),
            commands: [command, alt],
            preset: MenuItemPresetDeclaration(
                readiness: .setupRequired,
                isConfigurable: true,
                defaultPrimaryCommandID: command.id,
                defaultAlternateCommandIDs: [alt.id]
            )
        )
        let registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/keyed.spinnetplugin"), manifest: manifest))
        let primary = try ActionConfiguration(
            id: ActionID("keyed-primary"),
            pluginID: manifest.id,
            command: command,
            input: .object([
                "label": .string("Sample"),
                "notes": .string("Line one"),
                "folder": .string("/tmp"),
                "file": .string("/tmp/missing-slot-file.txt"),
                "api_key": .string("main"),
                "verbose": .bool(true),
                "mode": .string("Fast")
            ])
        )
        let secondary = try ActionConfiguration(id: ActionID("keyed-alt"), pluginID: manifest.id, command: alt, input: .null)
        let item = try MenuItemConfiguration(primaryActionID: primary.id, alternateActionIDs: [secondary.id])
        let configuration = try HostConfiguration(actions: [primary, secondary], menu: MenuConfiguration(items: [item]))
        return (HostConfigurationEditor(registry: registry, configuration: configuration), try privacy([manifest]))
    }

    static func singleFieldsSheet() throws -> (editor: HostConfigurationEditor, privacy: PrivacyPermissionsModel) {
        let shortcutCmd = CommandDeclaration(
            id: CommandID("single.shortcut"),
            title: "Run Shortcut",
            isConfigurable: true,
            configurationField: CommandConfigurationField(kind: .shortcut),
            hostServiceID: "system.runShortcut"
        )
        let serviceCmd = CommandDeclaration(
            id: CommandID("single.service"),
            title: "Invoke Service",
            isConfigurable: true,
            configurationField: CommandConfigurationField(kind: .text, placeholder: "Service name"),
            hostServiceID: "system.runService"
        )
        let hotkeyCmd = CommandDeclaration(
            id: CommandID("single.hotkey"),
            title: "Send Keystroke",
            isConfigurable: true,
            configurationField: CommandConfigurationField(kind: .keyboardShortcut),
            hostServiceID: "keyboard.press"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.singles"),
            name: "Singles Plugin",
            version: "1.0.0",
            commands: [shortcutCmd, serviceCmd, hotkeyCmd],
            preset: MenuItemPresetDeclaration(
                readiness: .setupRequired,
                isConfigurable: true,
                defaultPrimaryCommandID: shortcutCmd.id,
                defaultAlternateCommandIDs: [serviceCmd.id, hotkeyCmd.id]
            )
        )
        let registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/singles.spinnetplugin"), manifest: manifest))
        let a1 = try ActionConfiguration(id: ActionID("s1"), pluginID: manifest.id, command: shortcutCmd, input: .string("Daily Brief"))
        let a2 = try ActionConfiguration(id: ActionID("s2"), pluginID: manifest.id, command: serviceCmd, input: .string("Summarize"))
        let a3 = try ActionConfiguration(id: ActionID("s3"), pluginID: manifest.id, command: hotkeyCmd, input: .object([
            "key_code": .number(Double(kVK_ANSI_C)),
            "modifiers": .array([.string("command"), .string("shift")]),
            "display_value": .string("⇧⌘C")
        ]))
        let item = try MenuItemConfiguration(primaryActionID: a1.id, alternateActionIDs: [a2.id, a3.id])
        let configuration = try HostConfiguration(actions: [a1, a2, a3], menu: MenuConfiguration(items: [item]))
        return (HostConfigurationEditor(registry: registry, configuration: configuration), try privacy([manifest]))
    }

    static func endpointConsentSheet() throws -> (editor: HostConfigurationEditor, privacy: PrivacyPermissionsModel) {
        let command = CommandDeclaration(
            id: CommandID("net.call"),
            title: "Call Endpoint",
            execution: .javascript,
            isConfigurable: true,
            script: "call.js",
            configurationFields: [
                .init(kind: .httpsEndpoint, title: "Endpoint", key: "endpoint")
            ]
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.net"),
            name: "Net Plugin",
            version: "1.0.0",
            capabilities: [.contactHTTPS],
            capabilityScopes: [
                PluginCapabilityScope(capability: .contactHTTPS, commandIDs: [command.id],
                                      dataTypes: ["text"], includesExistingHostData: false,
                                      httpsHosts: ["api.example.com"], externalApps: [])
            ],
            commands: [command],
            preset: MenuItemPresetDeclaration(readiness: .setupRequired, isConfigurable: true)
        )
        let registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/net.spinnetplugin"), manifest: manifest))
        let action = try ActionConfiguration(
            id: ActionID("net-call"),
            pluginID: manifest.id,
            command: command,
            input: .object(["endpoint": .string("https://self.example.org/v1")])
        )
        let configuration = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(items: [try MenuItemConfiguration(primaryActionID: action.id)])
        )
        return (HostConfigurationEditor(registry: registry, configuration: configuration), try privacy([manifest]))
    }

    static func settingsOverrideSheet() throws -> (
        editor: HostConfigurationEditor,
        privacy: PrivacyPermissionsModel,
        resolvedSettings: [String: JSONValue]
    ) {
        let command = CommandDeclaration(
            id: CommandID("override.run"),
            title: "Translate",
            execution: .javascript,
            isConfigurable: true,
            script: "translate.js"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.override"),
            name: "Override Plugin",
            version: "1.0.0",
            commands: [command],
            preset: MenuItemPresetDeclaration(readiness: .setupRequired, isConfigurable: true),
            settingsFields: [
                .init(kind: .choice, title: "Language", choices: ["English", "French"], key: "language", overridable: true),
                .init(kind: .toggle, title: "Keep Formatting", key: "formatting", overridable: true),
                .init(kind: .text, title: "Prefix", placeholder: "Optional prefix", key: "prefix", overridable: true)
            ],
            defaultSettings: [
                "language": .string("English"),
                "formatting": .bool(true),
                "prefix": .string("> ")
            ]
        )
        let registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/override.spinnetplugin"), manifest: manifest))
        let action = try ActionConfiguration(
            id: ActionID("override-run"),
            pluginID: manifest.id,
            command: command,
            input: .object(["prefix": .string("Note: ")])
        )
        let configuration = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(items: [try MenuItemConfiguration(primaryActionID: action.id)])
        )
        let resolved = manifest.resolvedSettings(stored: [:])
        return (HostConfigurationEditor(registry: registry, configuration: configuration), try privacy([manifest]), resolved)
    }
}
