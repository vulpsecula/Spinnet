import AppKit
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

extension XCTestCase {
    @MainActor
    func checkAppearance(_ name: String, width: CGFloat? = nil, scale: CGFloat = 1, margin: CGFloat = 8,
                         compareAccessibility: Bool = true, makeView: () -> NSView) throws {
        let previousAppearance = NSApplication.shared.appearance
        defer { NSApp.appearance = previousAppearance }

        let light = try XCTUnwrap(NSAppearance(named: .aqua))
        let dark = try XCTUnwrap(NSAppearance(named: .darkAqua))
        NSApp.appearance = light
        let view = makeView()
        view.updateHostEnvironment { $0.textScale = scale }
        assertOwnSizesAreFinite(in: view, name)
        let live = AppearanceTestWindow(view, appearance: light, width: width, margin: margin)
        defer { live.window.close() }
        let initialSize = live.measure()
        live.layout(size: initialSize)
        let initialAccessibility = compareAccessibility ? accessibilityDump(of: live.root) : ""

        NSApp.appearance = dark
        let darkView = makeView()
        darkView.updateHostEnvironment { $0.textScale = scale }
        let fresh = AppearanceTestWindow(darkView, appearance: dark, width: width, margin: margin)
        defer { fresh.window.close() }
        let darkSize = fresh.measure()
        fresh.layout(size: darkSize)
        live.window.appearance = dark
        live.layout(size: darkSize)
        XCTAssertEqual(live.measure().width, darkSize.width, accuracy: 0.5, name)
        XCTAssertEqual(live.measure().height, darkSize.height, accuracy: 0.5, name)
        if compareAccessibility {
            let actual = accessibilityDump(of: live.root)
            let expected = accessibilityDump(of: fresh.root)
            XCTAssertEqual(BoardAccessibilityDifference.compare(expected, actual), [], name)
            XCTAssertEqual(BoardAccessibilityDifference.compare(initialAccessibility, actual), [], name)
        }
        let difference = try BoardPixelDifference(render(fresh.root), render(live.root))
        XCTAssertTrue(difference.passes, "\(name): \(difference.changedRatio), \(difference.largestRegion)")
        try assertFocusFitsEachControl(in: live.root, name)
    }

    /// Before a view has a width it may be asked for its own size. Auto Layout
    /// stops the app over an infinite one, so none of a view's parts gives one.
    @MainActor
    private func assertOwnSizesAreFinite(in view: NSView, _ name: String) {
        let size = view.intrinsicContentSize
        XCTAssertTrue(abs(size.width) < 100_000 && abs(size.height) < 100_000,
                      "\(name): \(type(of: view)) reports \(size); see NSSize.asOwnSize")
        view.subviews.forEach { assertOwnSizesAreFinite(in: $0, name) }
    }

    @MainActor
    static func embed(_ view: NSView, in parent: NSView, fillWidth: Bool) {
        AppearanceTestSupport.embed(view, in: parent, fillWidth: fillWidth)
    }
}

private enum AppearanceTestSupport {

    @MainActor static func embed(_ view: NSView, in parent: NSView, fillWidth: Bool) {
        view.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            fillWidth ? view.trailingAnchor.constraint(equalTo: parent.trailingAnchor)
                : view.trailingAnchor.constraint(lessThanOrEqualTo: parent.trailingAnchor),
            view.topAnchor.constraint(equalTo: parent.topAnchor),
            view.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        ])
    }

    /// A borderless window larger than any twin. Each twin is a subview of
    /// its content view, framed by hand, so neither the twin's constraints
    /// nor an earlier content view can resize the window or the twin.
    @MainActor static func window(appearance: NSAppearance) -> NSWindow {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 2000, height: 1500), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = NSView()
        return window
    }

    static func background(dark: Bool) -> NSColor {
        HostStyle.rgb(dark ? 0x292B30 : 0xE5EAF4)
    }
}

@MainActor private struct AppearanceTestWindow {
    let root = AppearanceBackdrop()
    let holder = NSView()
    let window: NSWindow
    let view: NSView
    let margin: CGFloat

    init(_ view: NSView, appearance: NSAppearance, width: CGFloat? = nil, margin: CGFloat) {
        self.view = view
        self.margin = margin
        window = AppearanceTestSupport.window(appearance: appearance)
        root.frame = NSRect(x: 0, y: 0, width: 400, height: 240)
        window.contentView?.addSubview(root)
        if let width {
            // A height from the initial zero frame conflicts with the
            // content's constraints before fittingSize can measure it.
            holder.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(holder)
            AppearanceTestSupport.embed(view, in: holder, fillWidth: true)
            NSLayoutConstraint.activate([
                holder.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: margin),
                holder.topAnchor.constraint(equalTo: root.topAnchor, constant: margin),
                holder.widthAnchor.constraint(equalToConstant: width)
            ])
        } else {
            root.addSubview(view)
        }
    }

    func measure() -> NSSize {
        guard holder.superview != nil else { return view.fittingSize }
        // A wrapping label takes its height from the width a layout pass
        // has given it.
        root.layoutSubtreeIfNeeded()
        return holder.fittingSize
    }

    func layout(size: NSSize) {
        root.frame = NSRect(x: 0, y: 0, width: size.width + 2 * margin, height: size.height + 2 * margin)
        if holder.superview == nil { view.frame = NSRect(origin: NSPoint(x: margin, y: margin), size: size) }
        root.needsDisplay = true
        root.layoutSubtreeIfNeeded()
        // Auto Layout constrains a control's alignment rect, which can be
        // narrower than the frame that includes the cell's drawing margins.
        let rect = holder.superview == nil ? view.frame : view.alignmentRect(forFrame: view.frame)
        XCTAssertEqual(rect.width, size.width, accuracy: 0.5, "\(type(of: view)) frame \(view.frame)")
        XCTAssertEqual(rect.height, size.height, accuracy: 0.5, "\(type(of: view)) frame \(view.frame)")
    }
}

private final class AppearanceBackdrop: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        AppearanceTestSupport.background(dark: effectiveAppearance.isDark).setFill()
        bounds.fill()
    }
}
