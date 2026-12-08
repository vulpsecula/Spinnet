import AppKit

extension NSControl {
    /// Associate the field's caption without inserting another element
    /// into the page's reading order. Native clients can query the cell.
    func setPageAccessibilityTitle(_ title: String, using previous: NSTextField?) -> NSTextField {
        setAccessibilityLabel(nil)
        let label = previous ?? NSTextField(labelWithString: title)
        label.stringValue = title
        setAccessibilityTitleUIElement(label)
        cell?.setAccessibilityTitleUIElement(label)
        return label
    }
}
