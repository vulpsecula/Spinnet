import AppKit
import SwiftUI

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
        HostStyle.dynamicNSColor(light: 0x142450, dark: 0xFFFFFF, lightAlpha: wide ? 0.42 : 0.30, darkAlpha: wide ? 0.5 : 0.36)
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

/// Gives the SwiftUI scroll view around it the Host's scroller. Place it
/// in the scrolled content's background.
private struct HostScrollerInstaller: NSViewRepresentable {
    func makeNSView(context: Context) -> InstallerView { InstallerView() }
    func updateNSView(_ view: InstallerView, context: Context) { view.install() }

    final class InstallerView: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            install()
            if observer == nil {
                // The system's scroll bar setting changes the style back.
                observer = NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                                                                  object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.install() }
                }
            }
        }

        deinit { observer.map(NotificationCenter.default.removeObserver) }

        func install() {
            guard let scrollView = enclosingScrollView else { return }
            // Each setter retiles the scroll view, which lays SwiftUI out
            // again and calls this again: set only what differs.
            if !(scrollView.verticalScroller is HostScroller) {
                scrollView.verticalScroller = HostScroller()
            }
            if !scrollView.hasVerticalScroller { scrollView.hasVerticalScroller = true }
            if scrollView.hasHorizontalScroller { scrollView.hasHorizontalScroller = false }
            if scrollView.scrollerStyle != .overlay { scrollView.scrollerStyle = .overlay }
            if !scrollView.autohidesScrollers { scrollView.autohidesScrollers = true }
        }
    }
}

extension View {
    /// Shows the Host's overlay scroller on the enclosing scroll view while
    /// it scrolls. Apply to the scroll view's content.
    func hostScroller() -> some View {
        background(HostScrollerInstaller().frame(width: 0, height: 0))
    }
}

/// The content of a Host scroll view: laid out as `ScrollView` lays out its
/// content, with the Host's scroller installed.
struct HostScrolled<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack { content() }.hostScroller()
    }
}
