import AppKit
import SpinnetCore

/// A setting choice, after the Fields board: its title above in the field
/// label's style, 4 above a pop-up as wide as the picker.
final class PluginViewSettingPickerView: HostView {
    let label: HostLabel
    let popUp: PluginViewPopUpButton
    private let choices: [PluginViewChoice]

    init(title: String, choices: [PluginViewChoice], onChange: @escaping (String) -> Void) {
        self.choices = choices
        label = HostLabel(title, style: HostTextStyle(size: 12, weight: .semibold), color: PluginUIStyle.fieldLabel)
        popUp = PluginViewPopUpButton(spokenTitle: title, controlSize: .large,
                                      titles: choices.map(\.title)) { index in
            guard choices.indices.contains(index) else { return }
            onChange(choices[index].value)
        }
        super.init()
        setAccessibilityElement(false)
        label.accessibilityKind = .hidden
        popUp.setAccessibilityTitleUIElement(label)
        popUp.cell?.setAccessibilityTitleUIElement(label)
        addSubview(label)
        addSubview(popUp)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func select(value: String) {
        if let index = choices.firstIndex(where: { $0.value == value }), popUp.indexOfSelectedItem != index {
            popUp.selectItem(at: index)
        }
    }

    var popUpHeight: CGFloat {
        popUp.alignmentRect(forFrame: NSRect(origin: .zero, size: popUp.intrinsicContentSize)).height
    }

    /// The pop-up's own width, title and arrows, for a picker not stretched.
    var naturalWidth: CGFloat {
        max(label.intrinsicContentSize.width,
            popUp.alignmentRect(forFrame: NSRect(origin: .zero, size: popUp.intrinsicContentSize)).width)
    }

    func size(forWidth width: CGFloat) -> NSSize {
        NSSize(width: width, height: label.size(forWidth: width).height + PluginUIStyle.fieldLabelGap + popUpHeight)
    }

    override func layout() {
        super.layout()
        let title = label.size(forWidth: bounds.width)
        label.frame = NSRect(x: 0, y: 0, width: title.width, height: title.height)
        let rect = NSRect(x: 0, y: pixelRounded(title.height + PluginUIStyle.fieldLabelGap),
                          width: bounds.width, height: popUpHeight)
        popUp.frame = popUp.frame(forAlignmentRect: rect)
    }
}
