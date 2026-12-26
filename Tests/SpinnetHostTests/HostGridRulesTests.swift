import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class HostGridRulesTests: XCTestCase {
    private func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    func testPluginViewLanes() throws {
        XCTAssertEqual(PluginUIStyle.surfaceLane, 8)
        XCTAssertEqual(PluginUIStyle.textLane, 16)
        XCTAssertEqual(PluginUIStyle.surfaceRadius, HostStyle.Radius.panel - PluginUIStyle.surfaceLane,
                       "A surface's corner is concentric with the panel's 22")
        let harness = try PluginViewHarness()
        try harness.present(PluginViewHarness.detail(sections: [
            .object(["id": .string("first"), "title": .string("First"), "text": .string("Hello")])
        ], actions: [.object(["id": .string("copy"), "title": .string("Copy")])]))
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        let window = PluginViewPanelWindow(model: model)
        defer { window.close() }
        window.show(near: NSPoint(x: 600, y: 600))
        let root = try XCTUnwrap(window.contentView)
        root.layoutSubtreeIfNeeded()
        let detail = try XCTUnwrap(all(root).compactMap { $0 as? PluginViewDetailView }.first)
        let detailFrame = root.convert(detail.bounds, from: detail)
        XCTAssertEqual(detailFrame.minX, 8)
        XCTAssertEqual(detailFrame.maxX, PluginViewPanelWindow.width - 8)
        XCTAssertEqual(detail.layer?.cornerRadius, 14)
        XCTAssertNotNil(detail.layer?.backgroundColor, "The detail card is a surface with its own fill")
        let actions = try XCTUnwrap(all(root).compactMap { $0 as? PluginViewActionsRowView }.first)
        XCTAssertEqual(root.convert(actions.bounds, from: actions).minX, 16)
        XCTAssertEqual(PluginViewDetailSectionView.sideInset, 8, "Inside a surface its content sits 8 in")
        XCTAssertEqual(PagePresentation.imageSides.upperBound, Double(PluginViewPanelWindow.width - 16))
    }

    func testTitleBarButtonsSitEightIn() {
        XCTAssertEqual(HostStyle.titleBarInset, 8)
        XCTAssertEqual((HostStyle.titleBarHeight - HostStyle.titleBarButton) / 2, 8)
        XCTAssertEqual(HostStyle.panelContentInset, 16)
        XCTAssertEqual(HostStyle.panelSurfaceInset, 8)
        XCTAssertEqual(HostStyle.panelSurfaceRadius, 14)
    }

    func testFeedbackChipGeometry() throws {
        let chip = HostToastChip(text: "Capture Area", symbolName: nil)
        chip.showsSpinner = true
        chip.setAction("Cancel") {}
        chip.frame = NSRect(origin: .zero, size: chip.intrinsicContentSize)
        chip.layoutSubtreeIfNeeded()
        XCTAssertEqual(chip.frame.height, 32)
        XCTAssertEqual(chip.layer?.cornerRadius, 12)
        let action = try XCTUnwrap(chip.actionControl)
        XCTAssertEqual(action.frame.height, 24)
        XCTAssertEqual(action.layer?.cornerRadius, 8)
        XCTAssertEqual(chip.bounds.maxX - action.frame.maxX, 4)

        chip.reason = "No window is in front."
        chip.frame = NSRect(origin: .zero, size: chip.intrinsicContentSize)
        chip.layoutSubtreeIfNeeded()
        XCTAssertEqual(chip.frame.height, 52)
        XCTAssertEqual(chip.layer?.cornerRadius, 14)
        XCTAssertEqual(chip.bounds.maxX - action.frame.maxX, 6)
        XCTAssertEqual(HostToastChip.textInset, 12)
    }

    func testComponentValues() {
        XCTAssertEqual(HostStyle.Settings.footerHeight, 36)
        XCTAssertEqual(HostStyle.Settings.paneTitleGap, 20)
        XCTAssertEqual(HostStyle.Settings.navigationButtonWidth, 36)
        XCTAssertEqual(HostStyle.Settings.themeTilePadding, 4)
        XCTAssertEqual(HostStyle.Settings.themeTilePictureRadius + HostStyle.Settings.themeTilePadding,
                       HostStyle.Settings.Radius.sm, "The tile's 10 frame stays concentric")
        XCTAssertEqual(HostStyle.Settings.Radius.iconWell, 8)
    }

    func testCompactControlsAreTwentyEightHigh() {
        let recorder = MouseButtonCaptureView(frame: .zero)
        recorder.isCompact = true
        XCTAssertEqual(recorder.intrinsicContentSize.height, 28)
    }

    func testPluginControlValues() {
        XCTAssertEqual(PluginUIStyle.fieldHeight, 28)
        XCTAssertEqual(PluginUIStyle.fieldRadius, 10)
        XCTAssertEqual(2 * PluginUIStyle.fieldVerticalInset + 16, PluginUIStyle.fieldHeight)
        XCTAssertEqual(PluginUIStyle.Grid.tileInset, 4)
        XCTAssertEqual(PageCollectionMetrics.gridInset + PluginUIStyle.Grid.tileInset, PluginUIStyle.textLane)
        XCTAssertEqual(Double(PageCollectionMetrics.contentWidth), PageSizing.defaultItemsWidth)
        XCTAssertEqual(PluginUIStyle.List.cardPadding, 2)
        XCTAssertEqual(PluginUIStyle.List.rowRadius, PluginUIStyle.List.cardRadius - PluginUIStyle.List.cardPadding)
        XCTAssertEqual(PluginUIStyle.surfaceLane + PluginUIStyle.List.cardPadding + PluginUIStyle.List.rowPadding,
                       PluginUIStyle.textLane, "A List row's title lines up with the 16 lane")
        XCTAssertEqual(PluginViewActionsRowView.buttonSpacing, 8)
    }

    func testInlineSurfaces() throws {
        let banner = PluginFrameErrorBannerView()
        banner.update(message: "Spinnet needs your permission.", guidance: nil, repairTitle: "Open", repair: {})
        banner.frame = NSRect(origin: .zero, size: banner.size(forWidth: 424))
        banner.layoutSubtreeIfNeeded()
        XCTAssertEqual(banner.layer?.cornerRadius, 14)
        XCTAssertEqual(PluginFrameErrorBannerView.inset, 8)
        XCTAssertEqual(PluginFrameErrorBannerView.gap, 8, "The banner's leading icon keeps the banner's 8 gap")
        let output = PluginCommandOutputView.makeOutputView()
        XCTAssertEqual(output.layer?.cornerRadius, 14)
        XCTAssertEqual((output.documentView as? NSTextView)?.textContainerInset, NSSize(width: 8, height: 8))
        let dark = try XCTUnwrap(NSAppearance(named: .darkAqua))
        var fill: NSColor?
        dark.performAsCurrentDrawingAppearance { fill = PluginUIStyle.List.card.usingColorSpace(.sRGB) }
        XCTAssertEqual(try XCTUnwrap(fill).alphaComponent, 0.06, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(fill).redComponent, 1, accuracy: 0.001)
    }

    func testGlyphsSitFourFromTheirLabels() {
        XCTAssertEqual(HostStyle.Settings.glyphGap, 4)
        XCTAssertEqual(HostToastChip.glyphGap, 4)
        XCTAssertEqual(HostToastChip.actionGap, 8)
        XCTAssertEqual(HostStyle.Settings.popUpGap, 4)
        XCTAssertEqual(HostStyle.Settings.popUpPadding, 8)
        XCTAssertEqual(PageProgressComponentView.glyphGap, 4)
        XCTAssertEqual(PageProgressComponentView.blockGap, 8)
        XCTAssertEqual(PageFieldBoxComponentView.glyphGap, 4)
        XCTAssertEqual(PluginLibrarySearchRowView.fieldX, 12 + 14 + 4)
        XCTAssertEqual(ClipboardHistoryAppChip.iconLeading, 6 + 18 + 4)
        let pill = SettingsStatusPill(text: "Installed", tone: .good)
        let plain = HostLabel("Installed", style: HostStyle.Settings.Font.bodySm)
        XCTAssertGreaterThan(pill.intrinsicContentSize.width, plain.intrinsicContentSize.width)
    }

    func testSettingsGaps() {
        XCTAssertEqual(HostStyle.Settings.cardHeaderGap, 8)
        XCTAssertEqual(OpenMenuPanel.cardGap, 8)
        XCTAssertEqual(OpenMenuPanel.width, 2 * 8 + OpenMenuPanel.openWidth + 2 * OpenMenuPanel.closedWidth + 2 * 8)
        XCTAssertEqual(OpenMenuShortcutRowView.clearGap, 8)
        XCTAssertEqual(HostStyle.Settings.configurationStackGap, 16)
        XCTAssertEqual(HostStyle.Settings.appearanceSectionGap, 20)
        XCTAssertEqual(HostStyle.Settings.themeTileLabelGap, 8)
        XCTAssertEqual(HostStyle.Settings.marketplaceHeaderGap, 12)
        XCTAssertEqual(StageHintChipView.verticalPadding, 4)
        XCTAssertEqual(HostActivityMenuRow.inset, 10)
        XCTAssertEqual(HostActivityMenuRow.textX, 10 + 28 + 10)
    }
}
