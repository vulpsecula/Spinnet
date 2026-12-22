import AppKit
import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

@MainActor
final class PluginPageImageAndActivityTests: XCTestCase {
    func testImagesLoadedAndFailed() throws {
        let harness = try PageHarness()
        let picture = try makePicture()
        for fit in ["fit", "fill"] {
            let json = try JSONDecoder().decode(JSONValue.self, from: Data("""
            {"id":"image","title":"Image","content":[{"kind":"image","id":"artwork",
              "label":"Artwork","width":96,"height":80,"fit":"\(fit)",
              "source":{"url":"https://example.com/image.png"},"style":{"corner_radius":6}}]}
            """.utf8))
            try harness.open(json)
            let current = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
            guard case .image(let image)? = current.page.component("artwork") else { return XCTFail("Missing image") }
            try compareImage(image, model: current, state: .loaded(picture), name: fit)
            if fit == "fit" { try compareImage(image, model: current, state: .failed("Image unavailable"), name: "failed") }
        }
    }

    func testLoadingImageCentersTheSpinner() throws {
        let harness = try PageHarness()
        try harness.open(readAnswer("spotify-track"))
        let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
        guard case .image(let image)? = model.page.component("artwork") else { return XCTFail("Missing image") }
        let size = NSSize(width: CGFloat(image.width), height: CGFloat(image.height))
        try checkAppearance("page-image/loading") {
            let native = PageImageComponentView()
            native.update(image, state: .loading, retry: {})
            native.frame.size = size
            native.layoutSubtreeIfNeeded()
            // The Icons in Views board: the turning glyph over "Loading",
            // the two centred in the kept frame.
            let spinner = native.spinner, label = native.loadingLabel
            XCTAssertFalse(spinner.isHidden)
            XCTAssertFalse(label.isHidden)
            XCTAssertEqual(spinner.frame.width, 20)
            XCTAssertEqual(spinner.frame.midX, size.width / 2, accuracy: 0.5)
            XCTAssertEqual(label.frame.minY - spinner.frame.maxY, 4, accuracy: 0.5)
            XCTAssertEqual((spinner.frame.minY + label.frame.maxY) / 2, size.height / 2, accuracy: 0.5)
            return native
        }
    }

    func testFailedImageShowsItsReasonOnARedTint() throws {
        let harness = try PageHarness()
        try harness.open(JSONDecoder().decode(JSONValue.self, from: Data("""
        {"id":"image","title":"Image","content":[{"kind":"image","id":"artwork","label":"Artwork",
          "width":96,"height":96,"source":{"url":"https://example.com/large.png"}}]}
        """.utf8)))
        let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
        guard case .image(let image)? = model.page.component("artwork") else { return XCTFail("Missing image") }
        let native = PageImageComponentView()
        native.update(image, state: .failed("Too large"), retry: {})
        native.frame.size = NSSize(width: CGFloat(image.width), height: CGFloat(image.height))
        native.layoutSubtreeIfNeeded()
        XCTAssertFalse(native.reason.isHidden)
        XCTAssertEqual(native.reason.text, "Too large")
        XCTAssertLessThan(native.reason.frame.maxY, native.retry.frame.minY)
        let fill = try XCTUnwrap(native.layer?.backgroundColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) })
        XCTAssertGreaterThan(fill.redComponent, fill.blueComponent, "The Icons in Views board tints a failed frame red")
    }

    func testRetryButtonRequestsTheImageAgain() throws {
        var loads = 0
        let images = PluginPageImages(load: { _, _, _ in
            loads += 1
            throw CocoaError(.fileReadCorruptFile)
        }, background: { $0() }, executor: { $0() })
        let harness = try PageHarness(images: images)
        try harness.open(readAnswer("spotify-track"))
        let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
        let page = PluginPageView(model: model, fill: PluginPanelFill())
        let image = try XCTUnwrap(descendants(page).compactMap { $0 as? PageImageComponentView }.first)
        let button = try XCTUnwrap(descendants(image).compactMap { $0 as? NSButton }.first)
        XCTAssertFalse(button.isHidden)
        XCTAssertEqual(loads, 1)
        button.performClick(nil)
        XCTAssertEqual(loads, 2)
    }

    func testEmptyAndPopulatedActivityList() throws {
        let registry = HostActivities()
        let harness = try PageHarness(activities: registry)
        try harness.open(readAnswer("activity-list"))
        let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
        guard case .activityList(let declaration)? = model.page.component("held") else { return XCTFail("Missing list") }
        try compareActivities(model.activityList, declaration: declaration, name: "empty")
        var stops = 0
        try registry.register(owner: PageHarness.pluginID, pluginName: "Timer", kind: "keep_awake",
                              status: "12s remaining", id: "first") { stops += 1 }
        try registry.register(owner: PageHarness.pluginID, pluginName: "Task", kind: "native_lane",
                              status: "Running", id: "second") { XCTFail("A non-stoppable activity was stopped") }
        model.setActivityListVisible(true)
        try compareActivities(model.activityList, declaration: declaration, name: "two")
        let list = PluginPageActivityListComponentView(model: model.activityList)
        list.update(declaration)
        XCTAssertEqual(list.size(forWidth: 320).height, 44 + 1 + 44, "The Progress board: 44-point rows with a hairline between")
        let buttons = descendants(list).compactMap { $0 as? NSButton }
        XCTAssertEqual(buttons.map(\.isEnabled), [true, false])
        buttons.first?.performClick(nil)
        XCTAssertEqual(stops, 1)
        XCTAssertEqual(model.activityList.rows.map(\.id), ["second"])
    }

    private func compareImage(_ image: PluginPageImage, model: PluginPageModel, state: PageImageState, name: String) throws {
        try checkAppearance("page-image/\(name)") {
            let native = PageImageComponentView()
            native.update(image, state: state, retry: {})
            return native
        }
    }

    private func compareActivities(_ model: HostActivityListModel, declaration: PluginPageActivityList, name: String) throws {
        try checkAppearance("page-activities/\(name)", width: 320) {
            let native = PluginPageActivityListComponentView(model: model)
            native.update(declaration)
            return native
        }
    }

    private func readAnswer(_ name: String) throws -> JSONValue {
        let path = TestRepository.root.appendingPathComponent("PluginAPI/fixtures/pages/answers/\(name).json")
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: path))
        guard case .object(let answer) = value else { throw CocoaError(.fileReadCorruptFile) }
        return try XCTUnwrap(answer["page"])
    }

    private func makePicture() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(NSColor.systemBlue.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        context.setFillColor(NSColor.systemOrange.cgColor)
        context.fill(CGRect(x: 11, y: 3, width: 18, height: 14))
        return try XCTUnwrap(context.makeImage())
    }

    private func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
}
