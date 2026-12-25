import AppKit

extension NSView {
    /// Has AppKit call `mouseEntered` and `mouseExited` as the pointer comes
    /// over what shows of this view and leaves it, whichever window is key.
    /// Call it from `viewDidMoveToWindow()`; `options` asks for more.
    ///
    /// The view gets one area for each stay in a window:
    /// - The area follows the visible part by itself and is not replaced
    ///   meanwhile. AppKit calls `updateTrackingAreas()` at every step of a
    ///   scroll, and an area that was removed there never told its view that
    ///   the pointer left: each card that scrolled by kept its hover look.
    /// - A view that leaves its window under the pointer is not told either,
    ///   and its area stays silent once the view is back, so the next stay
    ///   needs a new one. A view that can be put back also ends its own
    ///   hover look.
    func trackPointer(_ options: NSTrackingArea.Options = []) {
        for case let area as PointerArea in trackingAreas { removeTrackingArea(area) }
        guard window != nil else { return }
        addTrackingArea(PointerArea(rect: .zero, options: options.union([.mouseEnteredAndExited, .activeAlways, .inVisibleRect]),
                                    owner: self))
    }

    /// Whether the pointer is over what shows of this view.
    var isUnderPointer: Bool {
        guard let window else { return false }
        // The visible rect of a view that does not clip is larger than the view.
        return visibleRect.intersection(bounds).contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }
}

/// The area `trackPointer()` added, beside any that AppKit's own controls add.
private final class PointerArea: NSTrackingArea {}
