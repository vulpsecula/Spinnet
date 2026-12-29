import SpinnetTestSupport
import AppKit
import SpinnetCore
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class SettingsEditorModeTwinTests: XCTestCase {
    private let pageSize = CGSize(width: 622, height: 738)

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
        try compare("removal-notice") { XCTAssertTrue($0.menuEditor.deleteSlot(at: 1)) }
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

    func testStageActionsAndSwitcherStates() throws {
        let model = try makeEditorModeTestModel()
        try checkAppearance("editor-stage-actions-default") {
            EditorTwinCanvas(page: SettingsEditorModeView(model: model), size: pageSize)
        }
        XCTAssertTrue(model.menuEditor.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari"))
        model.menuEditor.editingMenuIndex = 0
        try checkAppearance("editor-stage-actions-editing-app") {
            EditorTwinCanvas(page: SettingsEditorModeView(model: model), size: pageSize)
        }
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
        for _ in 0..<3 { try editor.insertSlot(.empty, at: editor.configuration.menu.slots.count) }
        let name = TestDefaults.suite("SettingsEditorModeTests")
        let defaults = TestDefaults.open(name)
        addTeardownBlock { TestDefaults.open(name).removePersistentDomain(forName: name) }
        let model = SettingsWindowModel(editor: editor, metadata: .current, defaults: defaults,
                                        accessibilityPermissionCheck: { true }, mouseInputConflictCheck: { _, _ in [] },
                                        trackpadConflictCheck: { _ in [] })
        model.selectPage(.menu)
        return model
    }
}
