import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class HostComponentGeometryTests: XCTestCase {
    func testFrameInsetsKeepValidOriginsAndNeverUseANullRectangle() {
        let rect = CGRect(x: 12, y: 23, width: 40, height: 60)
        XCTAssertEqual(rect.insetForFrame(dx: 4, dy: 6), rect.insetBy(dx: 4, dy: 6))
        XCTAssertEqual(rect.insetForFrame(dx: 20, dy: 30), rect.insetBy(dx: 20, dy: 30))
        XCTAssertEqual(rect.insetForFrame(dx: 21, dy: 0), .zero)
        XCTAssertEqual(rect.insetForFrame(dx: 0, dy: 31), .zero)
    }

    func testConfirmationGeometry() throws {
        let confirmation = HostConfirmation(title: "Delete all retained clipboard entries?",
            message: "This cannot be undone. Collection and Plugin grants do not change.",
            confirmTitle: "Clear History", isDestructive: true)
        let overlay = HostConfirmationOverlayView(confirmation: confirmation, requester: nil, respond: { _ in })
        overlay.frame = NSRect(x: 0, y: 0, width: 440, height: 420)
        overlay.layoutSubtreeIfNeeded()
        let glass = try XCTUnwrap(descendants(HostGlassContainer.self, in: overlay).first)
        XCTAssertEqual(glass.frame.width, 372)
        XCTAssertEqual(glass.cornerRadius, 22)
        let buttons = descendants(HostCapsuleButton.self, in: glass)
        XCTAssertEqual(buttons.map(\.title), ["Cancel", "Clear History"])
        XCTAssertEqual(buttons.map(\.frame.height), [28, 28])
        XCTAssertEqual(buttons.map(\.frame.width), [162, 162])
        XCTAssertEqual(buttons.map(\.frame.minX), [20, 190])
        XCTAssertEqual(buttons.map(\.focusRingType), [.none, .none])
        XCTAssertEqual(buttons.last?.role, .destructive)

        let notes = RunningAppIdentity(processIdentifier: -1, bundleIdentifier: "com.apple.Notes", launchDate: nil, name: "Notes")
        let quit = HostConfirmation.exit(.quit, of: "Notes", requestedBy: "Current App", target: notes)
        let quitOverlay = HostConfirmationOverlayView(confirmation: quit, requester: nil, respond: { _ in })
        quitOverlay.frame = NSRect(x: 0, y: 0, width: 440, height: 420)
        quitOverlay.layoutSubtreeIfNeeded()
        let labels = descendants(HostLabel.self, in: quitOverlay)
        let nameLabel = try XCTUnwrap(labels.first { $0.text == "Notes" })
        let stateLabel = try XCTUnwrap(labels.first { $0.text.hasPrefix("Running") })
        let nameFrame = quitOverlay.convert(nameLabel.bounds, from: nameLabel)
        let stateFrame = quitOverlay.convert(stateLabel.bounds, from: stateLabel)
        XCTAssertLessThan(nameFrame.minY, stateFrame.minY, "App name sits above its running state")
    }

    func testPluginViewFrameGeometry() throws {
        let bar = PluginFrameTitleBarView()
        bar.update(title: "Greeter", subtitle: "Say hello", isPinned: true,
                   togglePin: {}, close: {}, isBusy: true, operationBusy: nil)
        let width = PluginViewPanelWindow.width
        bar.frame.size = bar.size(forWidth: width)
        bar.layoutSubtreeIfNeeded()
        XCTAssertEqual(width, 440)
        XCTAssertEqual(bar.frame.height, 66)
        let buttons = descendants(HostCircleButton.self, in: bar)
        XCTAssertEqual(buttons.map(\.frame), [
            NSRect(x: 8, y: 8, width: 28, height: 28),
            NSRect(x: 404, y: 8, width: 28, height: 28)
        ])
        XCTAssertEqual(bar.busyLine.frame, NSRect(x: 20, y: 42, width: 400, height: 2))
        XCTAssertNil(bar.busyLine.accessibilityValue())
        XCTAssertEqual(bar.busyLine.accessibilityRole(), .group)
        let harness = try PluginViewHarness()
        try harness.present(PluginViewHarness.form(title: "Greeter", fields: [
            .object(["key": .string("name"), "kind": .string("text"), "title": .string("Name")])
        ], actions: [.object(["id": .string("greet"), "title": .string("Greet")])]))
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        let window = PluginViewPanelWindow(model: model)
        defer { window.close() }
        window.show(near: NSPoint(x: 600, y: 600))
        let view = try XCTUnwrap(window.contentView)
        view.layoutSubtreeIfNeeded()
        let form = try XCTUnwrap(descendants(PluginViewFormView.self, in: view).first)
        let contentFrame = view.convert(form.bounds, from: form)
        XCTAssertEqual(contentFrame.minX, 16)
        XCTAssertEqual(contentFrame.maxX, 424)
    }

    func testClipboardHistoryControlGeometry() throws {
        let header = ClipboardHistoryHeaderView()
        header.frame = NSRect(x: 0, y: 0, width: 640, height: 44)
        header.layoutSubtreeIfNeeded()
        let popups = descendants(NSPopUpButton.self, in: header).filter { !$0.pullsDown && !$0.isHidden }
        XCTAssertEqual(popups.map(\.titleOfSelectedItem), ["All Types", "Newest First"])
        XCTAssertEqual(popups.map(\.frame.height), [28, 28])
        XCTAssertEqual(popups.compactMap { $0.layer?.cornerRadius }, [10, 10])
        XCTAssertEqual(popups.map(\.focusRingType), [.none, .none])
        let footer = ClipboardHistoryFooterView()
        footer.frame = NSRect(x: 0, y: 0, width: 640, height: 44)
        footer.update(summary: "128 entries", busy: false)
        footer.layoutSubtreeIfNeeded()
        let clear = try XCTUnwrap(descendants(HostCapsuleButton.self, in: footer).first)
        XCTAssertEqual(clear.frame.height, 28)
        XCTAssertEqual(clear.subviews.first?.layer?.cornerRadius, 10)

        let imageDetail = ClipboardHistoryImageDetailContentView(image: nil, source: "Screenshot", restore: { _ in })
        imageDetail.frame = NSRect(x: 0, y: 0, width: 492, height: 296)
        imageDetail.layoutSubtreeIfNeeded()
        let detailButtons = descendants(ClipboardHistoryButton.self, in: imageDetail)
        let circularZoom = detailButtons.filter(\.isCircular)
        XCTAssertEqual(circularZoom.count, 2)
        XCTAssertEqual(circularZoom.map(\.frame.size), [NSSize(width: 24, height: 24), NSSize(width: 24, height: 24)])
        let detailActions = detailButtons.filter { $0.isBordered && !$0.isCircular }
        XCTAssertEqual(detailActions.map(\.frame.height), [28, 28])
    }

    func testContrastStrokeForPanelsAndCards() throws {
        var increaseContrast = false
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let theme = try XCTUnwrap(NSAppearance(named: appearance))
            var failure: Error?
            theme.performAsCurrentDrawingAppearance {
                do {
                for material in [HostGlass.panel, .sheet] {
                    increaseContrast = false
                    let glass = HostGlassView(glass: material, cornerRadius: material.cornerRadius,
                                              increaseContrast: { increaseContrast })
                    glass.appearance = NSAppearance(named: appearance)
                    XCTAssertTrue(glass.layer?.sublayers?.compactMap { $0 as? CAShapeLayer }.isEmpty ?? true)
                    increaseContrast = true
                    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
                    let stroke = try XCTUnwrap(glass.layer?.sublayers?.compactMap { $0 as? CAShapeLayer }.last)
                    XCTAssertEqual(stroke.lineWidth, 0.5)
                    let strokeColor = try XCTUnwrap(stroke.strokeColor)
                    XCTAssertEqual(strokeColor.alpha, 0.30, accuracy: 0.001)
                    if let srgb = NSColor(cgColor: strokeColor)?.usingColorSpace(.sRGB) {
                        let expectedChannel: CGFloat = appearance == .darkAqua ? 0xF5 / 255.0 : 0x1D / 255.0
                        XCTAssertEqual(srgb.redComponent, expectedChannel, accuracy: 0.02)
                    }
                }
                increaseContrast = false
                let card = HostCard(increaseContrast: { increaseContrast })
                XCTAssertEqual(card.layer?.borderWidth, 0.5)
                XCTAssertEqual(try XCTUnwrap(card.layer?.borderColor).alpha, 0.08, accuracy: 0.001)
                increaseContrast = true
                card.refreshLayerColors()
                XCTAssertEqual(card.layer?.borderWidth, 0.5)
                XCTAssertEqual(try XCTUnwrap(card.layer?.borderColor).alpha, 0.30, accuracy: 0.001)
                } catch { failure = error }
            }
            if let failure { throw failure }
        }
    }

    private func descendants<View: NSView>(_ type: View.Type, in root: NSView) -> [View] {
        root.subviews.flatMap { ($0 as? View).map { [$0] } ?? descendants(type, in: $0) }
    }
}
