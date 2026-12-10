import AppKit
import SwiftUI
import XCTest
@testable import SpinnetHost

extension XCTestCase {
    /// Compares an AppKit port with its SwiftUI original, side by side, as
    /// every port's twin tests do.
    ///
    /// Both are drawn `margin` points in on the same backdrop, at Text Size
    /// `scale`, in Light and then in Dark. With a `width`, the SwiftUI view is
    /// framed to it (leading) and the AppKit view is pinned to it; without
    /// one, each takes its fitting size. For each appearance it asserts:
    /// - fitting sizes within 0.5 pt;
    /// - the board pixel rule (`BoardPixelDifference`), on bitmaps of the
    ///   SwiftUI view's size;
    /// - matching accessibility dumps (`BoardAccessibilityDifference`),
    ///   unless `compareAccessibility` is false, for a port that reads to
    ///   VoiceOver differently on purpose (its own tests check it).
    /// Then it flips the Light AppKit view to Dark live and asserts that it
    /// draws as the fresh Dark one.
    ///
    /// Each appearance prints a `TWIN <name>/<light|dark>` line with the size
    /// difference, the changed-pixel ratio and the largest region. With
    /// SPINNET_TWIN_ARTIFACT_DIR set, a failing pair's images are written
    /// there; with SPINNET_TWIN_AX_DIR set, every pair's accessibility dumps,
    /// whose frames give each element's position at the screen's pixel scale.
    @MainActor
    func twin<Original: View>(_ name: String, width: CGFloat? = nil, scale: CGFloat = 1, margin: CGFloat = 8,
                              compareAccessibility: Bool = true,
                              appKit: () -> NSView, @ViewBuilder swiftUI: () -> Original) throws {
        let previousAppearance = NSApplication.shared.appearance
        defer { NSApp.appearance = previousAppearance }
        TwinComparison.enableAccessibility()

        var live: TwinMountedView?
        for appearance: NSAppearance.Name in [.aqua, .darkAqua] {
            let mode = try XCTUnwrap(NSAppearance(named: appearance))
            NSApp.appearance = mode
            let nativeView = appKit()
            nativeView.updateHostEnvironment { $0.textScale = scale }
            let swiftView = NSHostingView(rootView: swiftUI().frame(width: width, alignment: .leading)
                .padding(margin)
                .background(Color(nsColor: TwinComparison.background(dark: mode.isDark)))
                .environment(\.hostTextScale, scale))
            // Measured in a window: SwiftUI rounds its layout to the pixels
            // of the screen it draws on (half points at 2x), and to whole
            // points outside a window.
            let original = TwinComparison.window(appearance: mode)
            defer { original.close() }
            original.contentView?.addSubview(swiftView)
            let canvas = swiftView.fittingSize
            swiftView.frame = NSRect(origin: .zero, size: canvas)
            let reference = NSSize(width: canvas.width - 2 * margin, height: canvas.height - 2 * margin)
            let candidate = TwinMountedView(nativeView, appearance: mode, width: width, margin: margin)
            let measured = candidate.measure()
            let delta = NSSize(width: abs(reference.width - measured.width), height: abs(reference.height - measured.height))
            let id = "\(name)/\(appearance == .aqua ? "light" : "dark")"
            XCTAssertLessThanOrEqual(delta.width, 0.5, "\(id): \(reference) vs \(measured)")
            XCTAssertLessThanOrEqual(delta.height, 0.5, "\(id): \(reference) vs \(measured)")

            // Use equal bitmap dimensions so a sizing error does not mask a rendering error.
            swiftView.layoutSubtreeIfNeeded()
            candidate.layout(size: reference)
            let originalImage = try render(swiftView)
            let candidateImage = try render(candidate.root)
            let pixels = try BoardPixelDifference(originalImage, candidateImage)
            let metrics = String(format: "TWIN %@ Δ %.2f×%.2f pt, %.3f%% changed, largest %.0f pt\n",
                                 id, delta.width, delta.height, pixels.changedRatio * 100, pixels.largestRegion)
            FileHandle.standardOutput.write(Data(metrics.utf8))
            XCTAssertTrue(pixels.passes, id)
            if let output = ProcessInfo.processInfo.environment["SPINNET_TWIN_AX_DIR"] {
                // Both dumps, for reading layout positions at this pixel scale.
                let directory = URL(fileURLWithPath: output)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = id.replacingOccurrences(of: "/", with: "-")
                try accessibilityDump(of: swiftView).write(to: directory.appendingPathComponent("\(file)-swiftui.txt"),
                                                           atomically: true, encoding: .utf8)
                try accessibilityDump(of: candidate.root).write(to: directory.appendingPathComponent("\(file)-appkit.txt"),
                                                                atomically: true, encoding: .utf8)
            }
            if compareAccessibility {
                let originalAX = accessibilityDump(of: swiftView)
                let candidateAX = accessibilityDump(of: candidate.root)
                let differences = BoardAccessibilityDifference.compare(originalAX, candidateAX)
                XCTAssertTrue(differences.isEmpty, "\(id): \(differences.joined(separator: "; "))")
            }

            if !pixels.passes, let output = ProcessInfo.processInfo.environment["SPINNET_TWIN_ARTIFACT_DIR"] {
                let directory = URL(fileURLWithPath: output)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let stem = id.replacingOccurrences(of: "/", with: "-")
                for (kind, bitmap) in [("swiftui", originalImage), ("appkit", candidateImage)] {
                    try bitmap.representation(using: .png, properties: [:])?
                        .write(to: directory.appendingPathComponent("\(stem)-\(kind).png"))
                }
            }

            if let live {
                defer { live.window.close(); candidate.window.close() }
                live.window.appearance = mode
                live.layout(size: reference)
                let difference = try BoardPixelDifference(candidateImage, render(live.root))
                XCTAssertTrue(difference.passes, "\(name)/live-flip: \(difference.changedRatio), \(difference.largestRegion)")
            } else {
                live = candidate
            }
        }
    }

    /// Pins `view` to `parent`'s leading, top and bottom edges, and to its
    /// trailing edge when `fillWidth`, else within it.
    @MainActor
    static func embed(_ view: NSView, in parent: NSView, fillWidth: Bool) {
        TwinComparison.embed(view, in: parent, fillWidth: fillWidth)
    }
}

private enum TwinComparison {
    @MainActor static func enableAccessibility() {
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }
    }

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
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 2000, height: 1500), styleMask: [.borderless],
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

@MainActor private struct TwinMountedView {
    let root = TwinBackdrop()
    let holder = NSView()
    let window: NSWindow
    let view: NSView
    let margin: CGFloat

    init(_ view: NSView, appearance: NSAppearance, width: CGFloat? = nil, margin: CGFloat) {
        self.view = view
        self.margin = margin
        window = TwinComparison.window(appearance: appearance)
        root.frame = NSRect(x: 0, y: 0, width: 400, height: 240)
        window.contentView?.addSubview(root)
        root.addSubview(view)
        if let width {
            view.removeFromSuperview()
            root.addSubview(holder)
            TwinComparison.embed(view, in: holder, fillWidth: true)
            holder.frame.size.width = width
            holder.widthAnchor.constraint(equalToConstant: width).isActive = true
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
        let frame = NSRect(origin: NSPoint(x: margin, y: margin), size: size)
        if holder.superview == nil { view.frame = frame } else { holder.frame = frame }
        root.needsDisplay = true
        root.layoutSubtreeIfNeeded()
    }
}

private final class TwinBackdrop: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        TwinComparison.background(dark: effectiveAppearance.isDark).setFill()
        bounds.fill()
    }
}
