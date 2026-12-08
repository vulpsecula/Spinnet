import AppKit
import SpinnetCore
import SpinnetTestSupport
import SwiftUI
import XCTest
@testable import SpinnetHost

@MainActor
final class PluginPageTwinTests: XCTestCase {
    func testFieldsAndActions() throws {
        let (harness, model) = try pageFixture(#"""
        [
          {"kind":"text_field","id":"name","title":"Name","placeholder":"Enter a name","status":"Ready","accent":"teal"},
          {"kind":"multiline_text_field","id":"body","title":"Body","placeholder":"Enter a note","status":"Saved"},
          {"kind":"choice_field","id":"scope","title":"Scope","choices":["All results","Recent"]},
          {"kind":"toggle_field","id":"urgent","title":"Mark as urgent"},
          {"kind":"actions","id":"actions","actions":[{"id":"one","title":"Copy"},{"title":"Insert","perform":"selection.replace","input":"Text"},{"id":"three","title":"Done"}]}
        ]
        """#)
        try withExtendedLifetime(harness) {
            for component in model.page.content {
                try compare(component, model: model, width: 210)
            }
            let field = try XCTUnwrap(model.page.component("name"))
            model.didFocus("name")
            try compare(field, model: model, width: 210, suffix: "/focused")
        }
    }

    func testTextAndIcons() throws {
        let (harness, model) = try pageFixture(#"""
        [
          {"kind":"text","id":"intro","title":"Introduction","text":"Read the **notes** or [open the guide](https://example.com)."},
          {"kind":"text","id":"styled-markdown","text":"**CPU 25%** and [Memory](https://example.com).\n\nLoad is 10%.","style":{"font_size":17,"font_weight":"medium","color":"green","monospaced_digits":true}},
          {"kind":"text","id":"metric","text":"24%","style":{"font_size":28,"font_weight":"bold","color":"green","monospaced_digits":true}},
          {"kind":"text","id":"output","text":"First line\nSecond line","format":"output"},
          {"kind":"icon","id":"icon","source":{"symbol":"checkmark.circle.fill"},"size":24,"label":"Done","style":{"color":"green"}},
          {"kind":"icon","id":"missing","source":{"symbol":"spinnet.fixture.unknown"},"size":24},
          {"kind":"icon","id":"app","source":{"app":"com.apple.finder","symbol":"folder"},"size":32,"label":"Finder"}
        ]
        """#)
        try withExtendedLifetime(harness) {
            for component in model.page.content { try compare(component, model: model, width: 250) }
        }
    }

    func testBoxAndAdaptive() throws {
        let (harness, model) = try pageFixture(#"""
        [
          {"kind":"row","id":"row","style":{"padding":8,"background":"#224466","corner_radius":6},
           "content":[{"kind":"text","id":"first","text":"One"},{"kind":"text","id":"second","text":"Two"}]},
          {"kind":"column","id":"column","style":{"padding":8,"background":"#224466","corner_radius":6},
           "content":[{"kind":"text","id":"third","text":"Three"},{"kind":"text","id":"fourth","text":"Four"}]}
        ]
        """#)
        try withExtendedLifetime(harness) {
            for component in model.page.content { try compare(component, model: model, width: 252) }
        }
        let adaptive = try PluginPageTwinFixture.model(named: "adaptive")
        try withExtendedLifetime(adaptive.harness) {
            let component = try XCTUnwrap(adaptive.model.page.content.first)
            for width: CGFloat in [210, 600] { try compare(component, model: adaptive.model, width: width) }
        }
    }

    func testDeterminateProgress() throws {
        let (harness, model) = try pageFixture(#"""
        [
          {"kind":"progress","id":"native","title":"Preparing","value":0.45,"cancel":{"id":"cancel"}},
          {"kind":"progress","id":"coloured","title":"Installing","value":0.65,"style":{"color":"green"},"state":"cancelling","cancel":{"id":"cancel-colour"}},
          {"kind":"progress","id":"done","title":"Finished","state":"succeeded","stages":[{"id":"check","title":"Verify"},{"id":"apply","title":"Apply"}]},
          {"kind":"progress","id":"failed","title":"Install failed","state":"failed","stage":"link","stages":[{"id":"link","title":"Link"},{"id":"verify","title":"Verify"}]},
          {"kind":"progress","id":"cancelled","title":"Install stopped","state":"cancelled","status":"The activity was stopped before completion. You can retry the entire operation when you are ready."}
        ]
        """#)
        try withExtendedLifetime(harness) {
            for component in model.page.content { try compare(component, model: model, width: 280) }
        }
    }

    private func compare(_ component: PluginPageComponent, model: PluginPageModel, width: CGFloat,
                         suffix: String = "") throws {
        try twin("page-component/\(component.id)/\(Int(width))\(suffix)", width: width) {
            let native = PageComponentContentView(component, model: model)
            native.preferredWidth = width
            return native
        } swiftUI: {
            PageComponentView(model: model, component: component)
        }
    }

    private func pageFixture(_ components: String) throws -> (PageHarness, PluginPageModel) {
        let page = try JSONDecoder().decode(JSONValue.self, from: Data("""
        {"id":"fixture","title":"Fixture","content":\(components)}
        """.utf8))
        let harness = try PageHarness()
        try harness.open(page)
        return (harness, try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID)))
    }
}

enum PluginPageTwinFixture {
    static let names = ["grid", "list", "form", "cards", "progress", "detail", "activities", "adaptive", "viewport"]

    static func model(named name: String) throws -> (harness: PageHarness, model: PluginPageModel) {
        let paths = [
            "list": "pages/answers/brew-list-icons.json",
            "form": "pages/answers/compose-note.json",
            "cards": "pages/answers/monitor-metrics.json",
            "progress": "pages/answers/brew-task-running.json",
            "detail": "pages/answers/clips-detail.json",
            "activities": "pages/answers/activity-list.json",
            "adaptive": "adaptive-cards/cards.json",
            "viewport": "adaptive-layout/viewport.json"
        ]
        let page: JSONValue
        if name == "grid" {
            page = PageHarness.search(items: (1...24).map(String.init))
        } else {
            let path = try XCTUnwrap(paths[name])
            let url = TestRepository.root.appendingPathComponent("PluginAPI/fixtures/" + path)
            let answer = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
            guard case .object(let fields) = answer else { throw CocoaError(.fileReadCorruptFile) }
            page = try XCTUnwrap(fields["page"])
        }
        let harness = try PageHarness()
        try harness.open(page)
        return (harness, try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID)))
    }
}
