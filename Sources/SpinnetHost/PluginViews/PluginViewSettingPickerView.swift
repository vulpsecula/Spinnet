import AppKit
import SpinnetCore

final class PluginViewSettingPickerView: HostView {
    private let label: HostLabel
    private let popUp: PluginViewPopUpButton
    private let choices: [PluginViewChoice]
    private let spacing: CGFloat = 8

    init(title: String, choices: [PluginViewChoice], onChange: @escaping (String) -> Void) {
        self.choices = choices
        label = HostLabel(title, style: HostTextStyle(size: 10))
        popUp = PluginViewPopUpButton(spokenTitle: title, controlSize: .small,
                                      titles: choices.map(\.title)) { index in
            guard choices.indices.contains(index) else { return }
            onChange(choices[index].value)
        }
        super.init()
        setAccessibilityElement(false)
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

    private var popUpAlignmentSize: NSSize {
        popUp.alignmentRect(forFrame: NSRect(origin: .zero, size: popUp.intrinsicContentSize)).size
    }

    override var intrinsicContentSize: NSSize {
        let labelSize = label.intrinsicContentSize
        let popUpSize = popUpAlignmentSize
        return NSSize(width: labelSize.width + spacing + popUpSize.width,
                      height: max(labelSize.height, popUpSize.height))
    }

    override func layout() {
        super.layout()
        let labelSize = label.intrinsicContentSize
        let popUpSize = popUpAlignmentSize
        label.frame = NSRect(x: 0, y: pixelRounded((bounds.height - labelSize.height) / 2),
                             width: labelSize.width, height: labelSize.height)
        let popUpRect = NSRect(x: pixelRounded(labelSize.width + spacing),
                               y: pixelRounded((bounds.height - popUpSize.height) / 2),
                               width: popUpSize.width, height: popUpSize.height)
        popUp.frame = popUp.frame(forAlignmentRect: popUpRect)
    }
}
