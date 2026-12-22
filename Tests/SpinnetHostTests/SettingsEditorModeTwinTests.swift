import AppKit
import SpinnetCore
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class SettingsEditorModeTwinTests: XCTestCase {
    private let pageSize = CGSize(width: 1036, height: 736)

    func testMenuStates() throws {
        try compare("default") { _ in }
        try compare("app-overrides") { model in
            let editor = model.menuEditor
            XCTAssertTrue(editor.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari"))
            editor.emptySlot(at: 0)
        }
        try compare("selected") { $0.menuEditor.selectMenuItem(at: 2) }
        try compare("undo-and-redo") {
            $0.menuEditor.addEmptySlot()
            $0.menuEditor.addEmptySlot()
            $0.menuEditor.undoSlotEdit()
        }
        try compare("slot-limit") {
            for _ in $0.menuEditor.menuSlots.count..<12 { $0.menuEditor.addEmptySlot() }
        }
        try compare("removal-notice") { XCTAssertTrue($0.menuEditor.removeSlotNow(at: 1)) }
    }

    func testAppearanceSizes() throws {
        for size in MenuAppearanceConfiguration.Size.allCases {
            try compare("appearance-\(size.rawValue)") {
                $0.selectPage(.appearance)
                $0.appearance.menuSize = size.rawValue
            }
        }
    }

    func testSlotDragStates() throws {
        let native = try makeEditorModeTestModel()
        let frozen = FlowingStageLayerView.isFrozen
        let previousAppearance = NSApplication.shared.appearance
        defer {
            NSApp.appearance = previousAppearance
            FlowingStageLayerView.isFrozen = frozen
        }
        FlowingStageLayerView.isFrozen = true
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }

        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let mode = try XCTUnwrap(NSAppearance(named: appearance))
            NSApp.appearance = mode
            let appKit = SettingsEditorModeView(model: native)
            let candidate = mountDragTwin(appKit, appearance: mode)
            defer { candidate.close() }
            let nativeMenu = try XCTUnwrap(appKit.stage?.menuView)
            XCTAssertEqual(appKit.bounds.size, pageSize)
            for (state, phase) in [("cool", RadialMenuView.SlotDragPhase.moving), ("hot", .removing)] {
                nativeMenu.onSlotDragPhase?(phase)
                // Long enough for the settle spring even on a busy machine.
                RunLoop.main.run(until: Date().addingTimeInterval(1.0))
                appKit.layoutSubtreeIfNeeded()
                let id = "editor-drag-\(state)/\(name)"
                XCTAssertTrue(accessibilityDump(of: appKit).contains("Release to remove"), id)
            }
        }
    }

    func testPaletteAndSwitcherStates() throws {
        let model = try makeEditorModeTestModel()
        let enter = try Self.enterEvent()
        for enabled in [false, true] {
            model.menuEditor.editingMenuIndex = enabled ? nil : 0
            for hovered in [false, true] {
                let state = "\(enabled ? "enabled" : "disabled")-\(hovered ? "hovered" : "resting")"
                try checkAppearance("editor-switcher-\(state)") {
                    let button = MenuAppSwitcherButton(editor: model.menuEditor)
                    if hovered { button.mouseEntered(with: enter) }
                    return button
                }
                try checkAppearance("editor-palette-button-\(state)") {
                    let button = SettingsPaletteButton(icon: .plus, iconSize: 19, diameter: 36,
                                                       label: "Add empty Slot", action: {})
                    button.isEnabled = enabled
                    if hovered { button.mouseEntered(with: enter) }
                    return button
                }
            }
        }
    }

    func testPaletteInIsolation() throws {
        let model = try makeEditorModeTestModel()
        let editor = model.menuEditor
        for canArrange in [true, false] {
            if !canArrange {
                XCTAssertTrue(editor.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari"))
            }
            try checkAppearance("editor-tools-\(canArrange ? "default" : "app")") {
                MenuToolsPaletteView(editor: editor)
            }
        }
    }

    private static func enterEvent() throws -> NSEvent {
        try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
    }

    private func compare(_ name: String, configure: (SettingsWindowModel) -> Void) throws {
        let native = try makeEditorModeTestModel()
        configure(native)
        let wasFrozen = FlowingStageLayerView.isFrozen
        FlowingStageLayerView.isFrozen = true
        defer { FlowingStageLayerView.isFrozen = wasFrozen }
        try checkAppearance("editor-\(name)") {
            EditorTwinCanvas(page: SettingsEditorModeView(model: native), size: pageSize)
        }
    }

    private func mountDragTwin(_ view: NSView, appearance: NSAppearance) -> NSWindow {
        let frame = NSRect(origin: .zero, size: pageSize)
        let window = HostWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        let canvas = HostView()
        window.contentView = canvas
        canvas.frame = frame
        canvas.layer?.backgroundColor = HostStyle.rgb(appearance.isDark ? 0x292B30 : 0xE5EAF4).cgColor
        let wallpaper = SettingsStageView()
        canvas.addSubview(wallpaper)
        wallpaper.frame = frame
        canvas.addSubview(view)
        view.frame = frame
        canvas.layoutSubtreeIfNeeded()
        return window
    }
}

private final class EditorTwinCanvas: HostView {
    private let page: NSView
    private let size: CGSize

    init(page: NSView, size: CGSize) {
        self.page = page
        self.size = size
        super.init()
        addSubview(page)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override var fittingSize: NSSize { size }

    override func layout() {
        super.layout()
        page.frame = bounds
    }
}

extension NSView {
    fileprivate func descendant<View: NSView>(of type: View.Type) -> View? {
        (self as? View) ?? subviews.lazy.compactMap { $0.descendant(of: type) }.first
    }
}

extension XCTestCase {
    @MainActor
    func makeEditorModeTestModel() throws -> SettingsWindowModel {
        let editor = try makeEditor()
        for _ in 0..<3 { try editor.addEmptySlot() }
        let name = "SettingsEditorModeTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        let model = SettingsWindowModel(editor: editor, metadata: .current, defaults: defaults,
                                        accessibilityPermissionCheck: { true }, mouseInputConflictCheck: { _, _ in [] },
                                        trackpadConflictCheck: { _ in [] })
        model.selectPage(.menu)
        return model
    }
}
