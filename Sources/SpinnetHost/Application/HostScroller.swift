import AppKit

/// The Host's scroller: an overlay scroller, so it shows while the list
/// scrolls and fades after, drawn as a thin capsule in the design's quiet
/// ink instead of the system knob. It sits in the trailing inset the
/// Host's lists already keep, so it never covers their rows.
final class HostScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { true }

    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        10
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func drawKnob() {
        let knob = rect(for: .knob)
        guard knob.height > 0 else { return }
        // A 4-point capsule at the trailing edge; 6 points while hovered or
        // dragged, as the system's overlay scroller widens.
        let wide = isHighlighted || isHovered
        let width: CGFloat = wide ? 6 : 4
        let capsule = NSRect(x: bounds.maxX - width - 2, y: knob.minY + 2, width: width, height: max(knob.height - 4, width))
        HostStyle.dynamicNSColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: wide ? 0.42 : 0.30, darkAlpha: wide ? 0.5 : 0.36)
            .setFill()
        NSBezierPath(roundedRect: capsule, xRadius: width / 2, yRadius: width / 2).fill()
    }

    private var isHovered = false
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self)
        addTrackingArea(area)
        self.area = area
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true; super.mouseEntered(with: event) }
    override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true; super.mouseExited(with: event) }
}
