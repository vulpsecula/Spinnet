import AppKit

/// Page layouts measure their children against a width before assigning frames.
class PageLayoutView: HostView {
    var preferredWidth: CGFloat = 412
    private var pageRole: NSAccessibility.Role?
    private var pageAccessibilityChildren: [Any]?

    override var intrinsicContentSize: NSSize {
        size(forWidth: bounds.width > 0 ? bounds.width : preferredWidth)
    }

    func size(forWidth width: CGFloat) -> NSSize { .zero }

    /// The height of the line a row aligns this view on, from its top: the
    /// middle, unless something such as a field's title sits above the
    /// control.
    func controlCentre(forWidth width: CGFloat) -> CGFloat { size(forWidth: width).height / 2 }

    override func setAccessibilityRole(_ role: NSAccessibility.Role?) {
        pageRole = role
        super.setAccessibilityRole(role)
    }

    override func accessibilityRole() -> NSAccessibility.Role? { pageRole }

    override func setAccessibilityChildren(_ children: [Any]?) {
        pageAccessibilityChildren = children
        super.setAccessibilityChildren(children)
    }

    override func accessibilityChildren() -> [Any]? {
        pageAccessibilityChildren ?? NSAccessibility.unignoredChildren(from: subviews)
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return accessibilityChildren()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let previous = bounds.size
        super.setFrameSize(newSize)
        if newSize.width != previous.width { invalidateIntrinsicContentSize() }
        if newSize != previous { needsLayout = true }
    }

    func invalidatePageLayout() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    func place(_ view: NSView, x: CGFloat = 0, y: CGFloat, size: NSSize) {
        let left = pixelRounded(x), top = pixelRounded(y)
        view.frame = NSRect(x: left, y: top, width: max(0, pixelRounded(x + size.width) - left),
                            height: max(0, pixelRounded(y + size.height) - top))
    }
}

extension NSImage {
    /// SwiftUI draws an SF Symbol at its natural size but lays it out as wide
    /// as its alignment rectangle, which can be narrower than the image.
    var symbolLayoutWidth: CGFloat { alignmentRect.width }
    /// The symbol's baseline, down from the image's top, for
    /// `.firstTextBaseline` alignment with text. SwiftUI snaps it down to a
    /// whole point and lays the symbol out from there, but draws the image
    /// at its exact baseline, `symbolRaise` higher.
    var symbolBaseline: CGFloat { exactSymbolBaseline.rounded(.down) }
    var symbolRaise: CGFloat { exactSymbolBaseline - symbolBaseline }
    private var exactSymbolBaseline: CGFloat { size.height - alignmentRect.minY }
}
