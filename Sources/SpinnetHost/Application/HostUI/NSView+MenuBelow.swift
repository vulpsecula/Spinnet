import AppKit

extension NSView {
    static let menuBelowGap = HostStyle.Settings.Space.s1

    var menuAnchorBelow: NSPoint {
        NSPoint(x: bounds.minX, y: isFlipped ? bounds.maxY + Self.menuBelowGap : bounds.minY - Self.menuBelowGap)
    }

    @discardableResult
    func popUpMenuBelow(_ menu: NSMenu) -> Bool {
        menu.popUp(positioning: nil, at: menuAnchorBelow, in: self)
    }
}
