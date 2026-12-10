import AppKit
import SpinnetCore
import SwiftUI
import XCTest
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
        let original = try makeEditorModeTestModel()
        let native = try makeEditorModeTestModel()
        let frozen = FlowingStage.isFrozen
        let previousAppearance = NSApplication.shared.appearance
        defer {
            NSApp.appearance = previousAppearance
            FlowingStage.isFrozen = frozen
        }
        FlowingStage.isFrozen = true
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }

        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let mode = try XCTUnwrap(NSAppearance(named: appearance))
            NSApp.appearance = mode
            let swiftUI = NSHostingView(rootView: SettingsEditorMode(model: original)
                .frame(width: pageSize.width, height: pageSize.height))
            let appKit = SettingsEditorModeView(model: native)
            let reference = mountDragTwin(swiftUI, appearance: mode)
            let candidate = mountDragTwin(appKit, appearance: mode)
            defer { reference.close(); candidate.close() }
            let originalCanvas = try XCTUnwrap(reference.contentView)
            let nativeCanvas = try XCTUnwrap(candidate.contentView)
            let originalMenu = try XCTUnwrap(swiftUI.descendant(of: RadialMenuView.self))
            let nativeMenu = try XCTUnwrap(appKit.stage?.menuView)
            let measured = swiftUI.fittingSize
            let delta = CGSize(width: abs(measured.width - appKit.bounds.width),
                               height: abs(measured.height - appKit.bounds.height))
            XCTAssertLessThanOrEqual(delta.width, 0.5)
            XCTAssertLessThanOrEqual(delta.height, 0.5)
            for (state, phase) in [("cool", RadialMenuView.SlotDragPhase.moving), ("hot", .removing)] {
                originalMenu.onSlotDragPhase?(phase)
                nativeMenu.onSlotDragPhase?(phase)
                // Long enough for the settle spring even on a busy machine.
                RunLoop.main.run(until: Date().addingTimeInterval(1.0))
                swiftUI.layoutSubtreeIfNeeded()
                appKit.layoutSubtreeIfNeeded()
                let id = "editor-drag-\(state)/\(name)"
                let originalImage = try render(originalCanvas)
                let nativeImage = try render(nativeCanvas)
                let pixels = try BoardPixelDifference(originalImage, nativeImage)
                let metrics = String(format: "TWIN %@ Δ %.2f×%.2f pt, %.3f%% changed, largest %.0f pt\n",
                                     id, delta.width, delta.height, pixels.changedRatio * 100, pixels.largestRegion)
                FileHandle.standardOutput.write(Data(metrics.utf8))
                XCTAssertTrue(pixels.passes, id)
                if !pixels.passes, let output = ProcessInfo.processInfo.environment["SPINNET_TWIN_ARTIFACT_DIR"] {
                    let directory = URL(fileURLWithPath: output)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    for (kind, image) in [("swiftui", originalImage), ("appkit", nativeImage)] {
                        try image.representation(using: .png, properties: [:])?
                            .write(to: directory.appendingPathComponent("editor-drag-\(state)-\(name)-\(kind).png"))
                    }
                }
                let originalAX = accessibilityDump(of: swiftUI)
                let nativeAX = accessibilityDump(of: appKit)
                XCTAssertTrue(originalAX.contains("Release to remove"), id)
                let differences = BoardAccessibilityDifference.compare(originalAX, nativeAX)
                XCTAssertTrue(differences.isEmpty, "\(id) \(differences)")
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
                try twin("editor-switcher-\(state)") {
                    let button = MenuAppSwitcherButton(editor: model.menuEditor)
                    if hovered { button.mouseEntered(with: enter) }
                    return button
                } swiftUI: {
                    SettingsEditorMode(model: model).appSwitcher
                        .modifier(SettingsPaletteHover(isHovered: hovered))
                        .disabled(!enabled)
                }
                try twin("editor-palette-button-\(state)") {
                    let button = SettingsPaletteButton(icon: .plus, iconSize: 19, diameter: 36,
                                                       label: "Add empty Slot", action: {})
                    button.isEnabled = enabled
                    if hovered { button.mouseEntered(with: enter) }
                    return button
                } swiftUI: {
                    Button(action: {}) {
                        Phosphor(.plus, size: 19).frame(width: 36, height: 36).contentShape(Circle())
                    }
                    .buttonStyle(SettingsPaletteButtonStyle(isHovered: hovered))
                    .help("Add empty Slot")
                    .accessibilityLabel("Add empty Slot")
                    .disabled(!enabled)
                }
            }
        }
    }

    func testPaletteInIsolation() throws {
        let model = try makeEditorModeTestModel()
        let editor = model.menuEditor
        let original = SettingsEditorMode(model: model)
        for canArrange in [true, false] {
            if !canArrange {
                XCTAssertTrue(editor.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari"))
            }
            try twin("editor-tools-\(canArrange ? "default" : "app")") {
                MenuToolsPaletteView(editor: editor)
            } swiftUI: {
                VStack(spacing: 2) {
                    original.appSwitcher
                    Rectangle().fill(SwiftUIHostStyle.Chrome.line(0.14))
                        .frame(width: 22, height: 1).padding(.vertical, 4)
                    original.paletteButton(.plus, size: 19, label: "Add empty Slot", action: {})
                        .disabled(!canArrange)
                    original.paletteButton(.arrowUUpLeft, size: 18, label: "Undo Slot edit", action: {})
                        .disabled(!editor.canUndoSlotEdit)
                    original.paletteButton(.arrowUUpRight, size: 18, label: "Redo Slot edit", action: {})
                        .disabled(!editor.canRedoSlotEdit)
                }
                .padding(6)
                .frame(width: 48)
                .background(StageGlass(stageSize: .zero, cornerRadius: 24, veil: 0.62, blur: 24))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(SwiftUIHostStyle.Chrome.line(0.06), lineWidth: 0.5))
                .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.16), radius: 13, y: 10)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Menu tools")
            }
        }
    }

    private static func enterEvent() throws -> NSEvent {
        try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
    }

    private func compare(_ name: String, configure: (SettingsWindowModel) -> Void) throws {
        let original = try makeEditorModeTestModel()
        let native = try makeEditorModeTestModel()
        configure(original)
        configure(native)
        let wasFrozen = FlowingStage.isFrozen
        FlowingStage.isFrozen = true
        defer { FlowingStage.isFrozen = wasFrozen }
        try twin("editor-\(name)") {
            EditorTwinCanvas(page: SettingsEditorModeView(model: native), size: pageSize)
        } swiftUI: {
            SettingsEditorMode(model: original).frame(width: pageSize.width, height: pageSize.height)
        }
    }

    private func mountDragTwin(_ view: NSView, appearance: NSAppearance) -> NSWindow {
        let frame = NSRect(origin: .zero, size: pageSize)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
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
