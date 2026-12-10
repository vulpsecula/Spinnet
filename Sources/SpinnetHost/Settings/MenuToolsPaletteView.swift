import AppKit

final class MenuToolsPaletteView: PluginLibraryLayout {
    let appSwitcher: MenuAppSwitcherButton
    let add: SettingsPaletteButton
    let undo: SettingsPaletteButton
    let redo: SettingsPaletteButton

    private let editor: MenuEditorModel
    private let glass = StageGlassView(cornerRadius: 24, veil: 0.62, blur: 24)
    private let border = CAShapeLayer()
    private let rule = CALayer()

    init(editor: MenuEditorModel) {
        self.editor = editor
        appSwitcher = MenuAppSwitcherButton(editor: editor)
        add = SettingsPaletteButton(icon: .plus, iconSize: 19, diameter: 36,
                                    label: localized("Add empty Slot"), action: editor.addEmptySlot)
        undo = SettingsPaletteButton(icon: .arrowUUpLeft, iconSize: 18, diameter: 36,
                                     label: localized("Undo Slot edit"), action: editor.undoSlotEdit)
        redo = SettingsPaletteButton(icon: .arrowUUpRight, iconSize: 18, diameter: 36,
                                     label: localized("Redo Slot edit"), action: editor.redoSlotEdit)
        super.init()
        group(localized("Menu tools"))
        addSubview(glass)
        layer?.addSublayer(rule)
        glass.layer?.addSublayer(border)
        border.fillColor = nil
        border.lineWidth = 0.5
        for button in [appSwitcher, add, undo, redo] { addSubview(button) }
        update()
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: 48, height: 2 * 6 + 4 * 36 + 9 + 4 * 2) }

    func setStageSpace(_ space: NSView) { glass.setEditorStageSpace(space) }

    func update() {
        appSwitcher.update()
        add.isEnabled = editor.menuSlots.count < 12 && editor.canArrangeSlots
        undo.isEnabled = editor.canUndoSlotEdit
        redo.isEnabled = editor.canRedoSlotEdit
    }

    override func layout() {
        super.layout()
        glass.frame = bounds
        appSwitcher.frame = NSRect(x: 6, y: 6, width: 36, height: 36)
        add.frame = NSRect(x: 6, y: 55, width: 36, height: 36)
        undo.frame = add.frame.offsetBy(dx: 0, dy: 38)
        redo.frame = undo.frame.offsetBy(dx: 0, dy: 38)
        withoutLayerActions {
            rule.frame = NSRect(x: 13, y: 48, width: 22, height: 1)
            border.frame = bounds
            border.path = StageGlassView.outline(in: bounds.insetBy(dx: 0.25, dy: 0.25), radius: 23.75)
            glass.layer?.shadowPath = StageGlassView.outline(in: bounds, radius: 24)
        }
    }

    override func updateLayerColors() {
        withoutLayerActions {
            rule.backgroundColor = HostStyle.Chrome.line(0.14).cgColor
            border.strokeColor = HostStyle.Chrome.line(0.06).cgColor
            glass.layer?.shadowColor = HostStyle.Chrome.shadow.cgColor
            glass.layer?.shadowOpacity = 0.16
            glass.layer?.shadowRadius = 13
            glass.layer?.shadowOffset = NSSize(width: 0, height: -10)
        }
    }
}
