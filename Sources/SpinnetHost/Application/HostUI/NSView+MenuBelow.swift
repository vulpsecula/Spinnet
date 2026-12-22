import AppKit

extension NSView {
    /// Every menu a Host control opens starts 4 under it (the grid).
    static let menuBelowGap = HostStyle.Settings.Space.s1

    /// The point 4 under this view's foot on its leading edge, whichever
    /// way the view is flipped: where a menu it opens starts.
    var menuAnchorBelow: NSPoint {
        NSPoint(x: bounds.minX, y: isFlipped ? bounds.maxY + Self.menuBelowGap : bounds.minY - Self.menuBelowGap)
    }

    /// Opens `menu` 4 under this view, so it never covers the control that
    /// opened it.
    @discardableResult
    func popUpMenuBelow(_ menu: NSMenu) -> Bool {
        menu.popUp(positioning: nil, at: menuAnchorBelow, in: self)
    }
}
