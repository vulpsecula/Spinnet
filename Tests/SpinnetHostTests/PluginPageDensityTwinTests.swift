import AppKit
import SpinnetCore
import SwiftUI
import XCTest
@testable import SpinnetHost

@MainActor
final class PluginPageDensityTwinTests: XCTestCase {
    func testViewportChoosesProfilesAtTwoSizes() throws {
        let fixture = try PluginPageTwinFixture.model(named: "viewport")
        guard case .adaptive(let adaptive)? = fixture.model.page.content.first, let fit = adaptive.fit else {
            return XCTFail("Missing viewport fixture")
        }
        for (width, height, profile) in [(240.0, 170.0, "compact"), (680.0, 420.0, "spacious")] {
            let size = NSSize(width: width, height: height)
            XCTAssertEqual(ViewportChoice(adaptive: adaptive, fit: fit, size: size).profile.id, profile)
            try twin("page-viewport/\(profile)") {
                let region = PageViewportRegionView(model: fixture.model, onSizeChange: {})
                region.update(adaptive, fit: fit)
                return RegionFixture(region: region, size: size)
            } swiftUI: {
                PageViewportRegion(model: fixture.model, adaptive: adaptive, fit: fit)
                    .frame(width: width, height: height)
            }
        }
    }

    func testDensityOverrideCanHideText() throws {
        let fixture = try PluginPageTwinFixture.model(named: "adaptive")
        guard case .adaptive(let adaptive)? = fixture.model.page.content.first,
              case .column(let card)? = adaptive.content.first,
              case .text(let text)? = card.content.first else { return XCTFail("Missing text fixture") }
        let hidden = try PluginPageDensityTwinTests.hiddenOverride(for: text.id)
        try twin("page-density/hidden", width: 220) {
            let view = PageComponentContentView(.text(text), model: fixture.model)
            view.update(.text(text), overrides: [hidden])
            return view
        } swiftUI: {
            PageComponentView(model: fixture.model, component: .text(text))
                .environment(\.pageDensityOverrides, [hidden])
        }
    }

    func testSourceTextFreshAndStale() throws {
        let sources = HostRunSources(adapters: ["system.metrics": HostSourceAdapter(
            minimumInterval: 1, deadline: 1, authorize: { _, _ in },
            sample: { _, _, _ in .object(["cpu": .string("25%")]) }
        )], schedule: { _, _ in }, background: { $0() }, executor: { $0() })
        let harness = try PageHarness(sources: sources)
        let json = try JSONDecoder().decode(JSONValue.self, from: Data("""
        {"id":"source","title":"Source",
         "sources":[{"id":"live","perform":"system.metrics","input":{"metrics":["cpu"]},"every":1}],
         "content":[{"kind":"text","id":"value","title":"CPU","text":"Waiting",
           "bind":{"source":"live","pointer":"/cpu","format":"text"}}]}
        """.utf8))
        try harness.open(json)
        let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
        let component = try XCTUnwrap(model.page.component("value"))
        for visible in [true, false] {
            sources.setVisible(visible, pluginID: PageHarness.pluginID)
            XCTAssertEqual(model.sourceText("value")?.text, "25%")
            XCTAssertEqual(model.sourceText("value")?.isStale, !visible)
            try twin("page-source/\(visible ? "fresh" : "stale")", width: 220) {
                PageComponentContentView(component, model: model)
            } swiftUI: {
                PageComponentView(model: model, component: component)
            }
        }
    }

    private static func hiddenOverride(for id: String) throws -> PluginPageTextOverride {
        let json = try JSONDecoder().decode(JSONValue.self, from: Data("""
        {"id":"hidden","title":"Hidden","content":[
          {"kind":"adaptive","id":"adaptive","min_card_width":160,"max_columns":1,
           "content":[{"kind":"column","id":"card","content":[{"kind":"text","id":"\(id)","text":"Hidden"}]}],
           "fit":{"profiles":[{"id":"compact","min_card_width":160,"min_card_height":80,"overrides":[{"id":"\(id)","hidden":true}]}]}}]}
        """.utf8))
        let harness = try PageHarness()
        try harness.open(json)
        let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
        guard case .adaptive(let adaptive)? = model.page.content.first else { throw CocoaError(.fileReadCorruptFile) }
        return try XCTUnwrap(adaptive.fit?.profiles.first?.overrides.first)
    }

    private final class RegionFixture: HostView {
        private let region: PageViewportRegionView
        private let size: NSSize

        init(region: PageViewportRegionView, size: NSSize) {
            self.region = region
            self.size = size
            super.init()
            addSubview(region)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override var intrinsicContentSize: NSSize { size }

        override func layout() {
            super.layout()
            region.frame = bounds
        }
    }
}
