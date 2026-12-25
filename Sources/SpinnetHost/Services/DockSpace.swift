import AppKit

/// The side of a display the Dock is on.
enum DockSide: Equatable {
    case left, bottom, right

    /// From the value System Settings writes; the Dock is at the bottom until
    /// it is moved.
    init(orientation: String?) {
        switch orientation {
        case "left": self = .left
        case "right": self = .right
        default: self = .bottom
        }
    }
}

/// The Dock's own settings. They are not public API; the keys are the ones
/// System Settings writes.
struct DockSettings: Equatable {
    let side: DockSide
    let hidesItself: Bool

    static func current() -> DockSettings {
        let dock = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(dock)
        return DockSettings(
            side: DockSide(orientation: CFPreferencesCopyAppValue("orientation" as CFString, dock) as? String),
            hidesItself: CFPreferencesCopyAppValue("autohide" as CFString, dock) as? Bool ?? false
        )
    }

    /// The part of a display that windows and the Menu may use.
    ///
    /// A Dock that hides itself takes no space, but macOS can go on leaving
    /// its full height out of the visible frame, in every App, until the Dock
    /// starts again. So its side then reaches the display's edge.
    func usableFrame(visible: CGRect, of display: CGRect) -> CGRect {
        guard hidesItself else { return visible }
        let minX = side == .left ? display.minX : visible.minX
        let maxX = side == .right ? display.maxX : visible.maxX
        let minY = side == .bottom ? display.minY : visible.minY
        return CGRect(x: minX, y: minY, width: maxX - minX, height: visible.maxY - minY)
    }
}

extension NSScreen {
    /// `visibleFrame` without the space macOS may keep for a hidden Dock.
    /// Host code lays out within this, never within `visibleFrame`.
    var usableFrame: NSRect { DockSettings.current().usableFrame(visible: visibleFrame, of: frame) }
}
