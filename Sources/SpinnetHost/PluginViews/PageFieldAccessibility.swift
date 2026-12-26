import AppKit

extension NSControl {
    func setPageAccessibilityTitle(_ title: String, using previous: NSTextField?) -> NSTextField {
        setAccessibilityLabel(nil)
        let label = previous ?? NSTextField(labelWithString: title)
        label.stringValue = title
        setAccessibilityTitleUIElement(label)
        cell?.setAccessibilityTitleUIElement(label)
        return label
    }
}
