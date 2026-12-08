import AppKit
import SwiftUI
import XCTest
@testable import SpinnetHost

@MainActor
final class PluginWholePageTwinTests: XCTestCase {
    func testPublishedFixtures() throws {
        let previous = NSApplication.shared.appearance
        defer { NSApp.appearance = previous }
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }
        for appearance: NSAppearance.Name in [.aqua, .darkAqua] {
            NSApp.appearance = NSAppearance(named: appearance)
            for name in PluginPageTwinFixture.names {
                try compare(name, appearance: appearance)
            }
        }
    }

    private func compare(_ name: String, appearance: NSAppearance.Name) throws {
        let swift = try PluginPageTwinFixture.model(named: name)
        let appKit = try PluginPageTwinFixture.model(named: name)
        let width = PluginViewPanelWindow.width
        let fill = PluginPanelFill()
        let controller = PluginPageViewController(model: appKit.model, fill: fill)
        let original = NSHostingView(rootView: PluginPageContent(model: swift.model)
            .fixedSize(horizontal: true, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(HostGlassBackground(glass: .panel, cornerRadius: 0)))
        let oldWindow = mount(original, width: width, appearance: appearance)
        let newWindow = mount(controller.view, width: width, appearance: appearance)
        defer { oldWindow.close(); newWindow.close() }
        var candidateSize = NSSize.zero
        fill.onContentSize = { candidateSize = $0 }
        for view in [original, controller.view] { view.layoutSubtreeIfNeeded() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        let referenceSize = original.fittingSize
        let id = "whole-page/\(name)/\(appearance == .aqua ? "light" : "dark")"
        let delta = NSSize(width: abs(referenceSize.width - candidateSize.width),
                           height: abs(referenceSize.height - candidateSize.height))
        XCTAssertLessThanOrEqual(delta.width, 0.5, id)
        XCTAssertLessThanOrEqual(delta.height, 0.5, id)
        for window in [oldWindow, newWindow] {
            window.setContentSize(referenceSize)
            window.contentView?.layoutSubtreeIfNeeded()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))

        let native = controller.view
        let referenceImage = try render(original)
        let candidateImage = try render(native)
        let originalIndicators = animatedIndicators(in: original)
        let candidateIndicators = animatedIndicators(in: native)
        XCTAssertEqual(originalIndicators.count, candidateIndicators.count, id)
        for (left, right) in zip(originalIndicators, candidateIndicators) {
            XCTAssertEqual(left.frame.midX, right.frame.midX, accuracy: 1, id)
            XCTAssertEqual(left.frame.midY, right.frame.midY, accuracy: 1, id)
            XCTAssertEqual(left.frame.width, right.frame.width, accuracy: 1, id)
            XCTAssertEqual(left.frame.height, right.frame.height, accuracy: 1, id)
            let rect = left.frame.union(right.frame).insetBy(dx: -1, dy: -1)
            mask(rect, in: referenceImage)
            mask(rect, in: candidateImage)
        }

        let difference = try BoardPixelDifference(referenceImage, candidateImage)
        print(String(format: "TWIN %@ Δ %.2f×%.2f pt, %.3f%% changed, largest %.0f pt",
                     id, delta.width, delta.height, difference.changedRatio * 100, difference.largestRegion))
        XCTAssertTrue(difference.passes, id)
        if !difference.passes, let output = ProcessInfo.processInfo.environment["SPINNET_TWIN_ARTIFACT_DIR"] {
            let directory = URL(fileURLWithPath: output)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let stem = id.replacingOccurrences(of: "/", with: "-")
            for (kind, bitmap) in [("swiftui", referenceImage), ("appkit", candidateImage)] {
                try bitmap.representation(using: .png, properties: [:])?
                    .write(to: directory.appendingPathComponent("\(stem)-\(kind).png"))
            }
        }
        let accessibility = BoardAccessibilityDifference.compare(accessibilityDump(of: original), accessibilityDump(of: native))
        XCTAssertTrue(accessibility.isEmpty, "\(id) \(accessibility.joined(separator: ", "))")
    }

    private func mount(_ view: NSView, width: CGFloat, appearance: NSAppearance.Name) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 650),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = view
        return window
    }

    private func animatedIndicators(in root: NSView) -> [(frame: NSRect, view: NSProgressIndicator)] {
        func walk(_ view: NSView) -> [NSProgressIndicator] {
            guard !view.isHidden else { return [] }
            if let indicator = view as? NSProgressIndicator, indicator.isIndeterminate { return [indicator] }
            return view.subviews.flatMap(walk)
        }
        return walk(root).map { view in
            let frame = root.convert(view.bounds, from: view)
            let y = root.isFlipped ? frame.minY : root.bounds.height - frame.maxY
            return (NSRect(x: frame.minX, y: y, width: frame.width, height: frame.height), view)
        }.sorted { $0.frame.minY < $1.frame.minY }
    }

    private func mask(_ points: NSRect, in image: NSBitmapImageRep) {
        let scale = CGFloat(image.pixelsWide) / image.size.width
        let rect = points.applying(.init(scaleX: scale, y: scale)).integral
        let clipped = rect.intersection(NSRect(x: 0, y: 0, width: image.pixelsWide, height: image.pixelsHigh))
        guard !clipped.isEmpty else { return }
        var channels = Array(repeating: UInt(0), count: image.samplesPerPixel)
        for y in Int(clipped.minY)..<Int(clipped.maxY) {
            for x in Int(clipped.minX)..<Int(clipped.maxX) {
                image.setPixel(&channels, atX: x, y: y)
            }
        }
    }
}
