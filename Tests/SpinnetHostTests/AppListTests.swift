import SpinnetTestSupport
import AppKit
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

@MainActor
final class AppListTests: XCTestCase {
    private let safari = ListedApp(name: "Safari", bundleID: "com.apple.Safari", url: nil)
    private let notes = ListedApp(name: "Notes", bundleID: "com.apple.Notes", url: nil)
    private let figma = ListedApp(name: "Figma", bundleID: "com.figma.Desktop", url: nil)
    private let designer = ListedApp(name: "Affinity Designer", bundleID: "com.seriflabs.designer", url: nil)

    private func catalog(running: [ListedApp] = [], installed: [ListedApp] = []) -> AppCatalog {
        let catalog = AppCatalog(defaults: TestDefaults.open(), running: { running },
                                 installed: { installed }, runInBackground: { $0() }, deliver: { $0() })
        catalog.refresh {}
        return catalog
    }

    private func names(_ model: AppListModel) -> [String] {
        model.rows.map {
            switch $0.kind {
            case .header(let title): return "# \(title)"
            case .app(let app): return app.name
            }
        }
    }

    func testAnAppIsListedOnceUnderTheFirstSectionThatHasIt() {
        let model = AppListModel(catalog: catalog(running: [notes, safari], installed: [designer, figma, notes, safari])) { [safari] in
            AppListContent(leading: [.init(title: "Have their own Menu", items: [.init(app: safari, detail: "3 Slots", mark: .chosen)])])
        }
        XCTAssertEqual(names(model), ["# Have their own Menu", "Safari", "# Running", "Notes", "# Applications", "Affinity Designer", "Figma"])
        XCTAssertEqual(model.highlightedApp, safari, "opens on what is chosen")
    }

    func testSearchPutsTheBestMatchFirstAndFallsBackToFinder() {
        let model = AppListModel(catalog: catalog(installed: [designer, figma, notes, safari])) { AppListContent() }
        model.search("de")
        XCTAssertEqual(names(model), ["# Best match", "Affinity Designer", "Figma"], "a word before a bundle identifier")
        XCTAssertEqual(model.highlightedApp, designer)
        model.search("FIG")
        XCTAssertEqual(model.highlightedApp, figma)
        model.search("figmo")
        XCTAssertEqual(names(model), [])
        XCTAssertEqual(model.highlight, .finder)
    }

    func testATypedBundleIdentifierIsOfferedOnlyWhereItCanBeUsed() {
        let identifier = "com.example.not-installed-\(UUID().uuidString.lowercased())"
        let accepting = AppListModel(catalog: catalog(installed: [safari])) { AppListContent() }
        accepting.search(identifier)
        XCTAssertEqual(names(accepting), ["# Not on this Mac", identifier])
        let refusing = AppListModel(catalog: catalog(installed: [safari])) { AppListContent(acceptsBundleIdentifiers: false) }
        refusing.search(identifier)
        XCTAssertEqual(names(refusing), [])
    }

    func testRemovalLosesOnlyItsFillWhenThePointerLeaves() throws {
        let title = "Remove Safari’s Menu"
        let model = AppListModel(catalog: catalog()) { AppListContent(removal: .init(title: title, perform: {})) }
        let view = AppListView(model: model, listHeight: 208)
        var removed = false
        view.onRemoval = { removed = true }
        let row = try XCTUnwrap(view.subviews.compactMap { $0 as? AppListRowView }.first { $0.accessibilityLabel() == title })
        let layer = try XCTUnwrap(row.layer)
        XCTAssertNil(layer.backgroundColor)
        row.mouseEntered(with: NSEvent())
        XCTAssertEqual(try XCTUnwrap(layer.backgroundColor).alpha, 0.18, accuracy: 0.001)
        row.mouseExited(with: NSEvent())
        XCTAssertNil(layer.backgroundColor)
        XCTAssertEqual(row.subviews.compactMap { $0 as? HostLabel }.first?.textColor, HostStyle.Chrome.refusedText)
        XCTAssertEqual(row.subviews.compactMap { $0 as? HostIconView }.first?.color, HostStyle.Chrome.refusedText)
        view.chooseHighlighted()
        XCTAssertFalse(removed)
        _ = view.control(view.search.field, textView: NSTextView(), doCommandBy: #selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(model.highlight, .removal)
        XCTAssertEqual(try XCTUnwrap(layer.backgroundColor).alpha, 0.18, accuracy: 0.001)
    }

    func testArrowsVisitTheAppsThenFinderThenTheRemoval() {
        let model = AppListModel(catalog: catalog(running: [safari], installed: [notes])) {
            AppListContent(removal: .init(title: "Remove", perform: {}))
        }
        XCTAssertEqual(model.highlightedApp, safari)
        model.moveHighlight(by: -1)
        XCTAssertEqual(model.highlightedApp, safari, "stops at the top")
        model.moveHighlight(by: 1)
        XCTAssertEqual(model.highlightedApp, notes)
        model.moveHighlight(by: 1)
        XCTAssertEqual(model.highlight, .finder)
        model.moveHighlight(by: 5)
        XCTAssertEqual(model.highlight, .removal)
    }

    func testTheChosenRowStaysClearOfTheFadedEdges() throws {
        let apps = (0..<30).map { ListedApp(name: "App \($0)", bundleID: "com.example.app\($0)", url: nil) }
        let content = AppListContent(leading: [.init(title: nil, items: apps.map { .init(app: $0) })])
        let model = AppListModel(catalog: AppCatalog(defaults: TestDefaults.open(), running: { [] },
                                                     installed: { [] }, runInBackground: { $0() }, deliver: { $0() })) { content }
        let view = AppListView(model: model, listHeight: 208)
        let window = HostWindow(contentRect: NSRect(origin: .zero, size: view.intrinsicContentSize),
                                styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let scroll = try XCTUnwrap(all(view).compactMap { $0 as? HostScrollView }.first)
        XCTAssertGreaterThan(scroll.fadeLength, 0)

        for selector in [#selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:))] {
            for _ in 0..<15 {
                _ = view.control(view.search.field, textView: NSTextView(), doCommandBy: selector)
                let row = try XCTUnwrap(all(view).compactMap { $0 as? AppListRowView }.first { $0.isHighlighted })
                let visible = scroll.contentView.bounds, list = try XCTUnwrap(scroll.documentView).bounds
                XCTAssertGreaterThanOrEqual(row.frame.minY, min(visible.minY + scroll.fadeLength, visible.minY == 0 ? 0 : .infinity) - 0.5)
                XCTAssertLessThanOrEqual(row.frame.maxY, visible.maxY == list.maxY ? list.maxY : visible.maxY - scroll.fadeLength + 0.5)
            }
        }
    }

    func testAListForSeveralAppsStaysOpenAndAListForOneCloses() throws {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.borderless],
                                backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let anchor = NSView(frame: NSRect(x: 100, y: 300, width: 120, height: 28))
        window.contentView?.addSubview(anchor)
        window.orderFrontRegardless()
        var chosen: [ListedApp] = []
        for staysOpen in [false, true] {
            chosen = []
            let list = AppListPresenter(alignment: .leading, staysOpen: staysOpen, catalog: catalog(running: [safari, notes]),
                                        content: { AppListContent(isChosen: { chosen.contains($0) }) }, onChoose: { chosen.append($0) })
            list.present(under: anchor)
            let view = try XCTUnwrap(list.listView)
            XCTAssertTrue(view.control(view.search.field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:))))
            XCTAssertEqual(chosen, [safari])
            XCTAssertEqual(list.isPresented, staysOpen)
            if staysOpen { XCTAssertEqual(view.model.rows.first { $0.app == safari }?.mark, .chosen) }
            list.close()
            XCTAssertFalse(list.isPresented)
        }
    }

    func testTheListCastsItsOwnShadowWithoutTheSystemsDarkLine() throws {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let anchor = NSView(frame: NSRect(x: 100, y: 500, width: 128, height: 28))
        window.contentView?.addSubview(anchor)
        window.orderFrontRegardless()
        let list = AppListPresenter(alignment: .trailing, catalog: catalog(running: [safari]),
                                    content: { AppListContent() }, onChoose: { _ in })
        list.present(under: anchor)
        let panel = try XCTUnwrap(list.panel)
        let shadow = try XCTUnwrap(list.shadow)
        XCTAssertFalse(panel.hasShadow, "The system's shadow draws a dark line")
        XCTAssertFalse(shadow.window.hasShadow)
        XCTAssertTrue(shadow.window.isVisible)
        XCTAssertTrue(shadow.window.parent === panel)
        XCTAssertEqual(shadow.window.frame, panel.frame.insetBy(dx: -shadow.view.margin, dy: -shadow.view.margin))
        XCTAssertTrue(shadow.window.requestedIgnoresMouseEvents, "Clicks beside the list reach what is there")
        XCTAssertFalse(shadow.window.canBecomeKey)
        XCTAssertEqual(shadow.view.cornerRadius, AppListPanel.cornerRadius)
        let nearTheTop = NSRect(x: 100, y: (NSScreen.main?.frame.maxY ?? 900) - 400, width: 416, height: 480)
        XCTAssertEqual(shadow.window.constrainFrameRect(nearTheTop, to: NSScreen.main), nearTheTop,
                       "The menu bar does not push the shadow away from the list")
        let reach = AppListPanel.shadows(dark: true).map { $0.shadowBlurRadius * 2 + abs($0.shadowOffset.height) }.max()
        XCTAssertGreaterThanOrEqual(shadow.view.margin, try XCTUnwrap(reach), "The shadow fades out inside its window")
        let surface = try XCTUnwrap(panel.contentView?.layer)
        XCTAssertTrue(surface.masksToBounds, "The glass's own shadow would show as square corners")
        XCTAssertEqual(surface.cornerRadius, AppListPanel.cornerRadius)

        list.close()
        XCTAssertFalse(shadow.window.isVisible, "It goes away with the list")
        XCTAssertNil(shadow.window.parent)
    }

    func testAnAppParameterShowsTheAppAndSaysWhenItIsGone() {
        var written: [String] = []
        let view = AppParameterView(value: "/System/Applications/Calculator.app", label: "App") { written.append($0) }
        XCTAssertEqual(view.popUp.titles, ["Calculator"])
        XCTAssertNotNil(view.popUp.icon)
        XCTAssertFalse(view.isShowingMissing)
        view.updateValue("/Applications/Spinnet Missing \(UUID().uuidString)/Books.app")
        XCTAssertEqual(view.missing.text, "Books was deleted")
        XCTAssertEqual(view.popUp.titles, ["Choose App"])
        XCTAssertNil(view.popUp.icon)
        view.updateValue("")
        XCTAssertFalse(view.isShowingMissing)
        XCTAssertEqual(view.popUp.titles, ["Choose App"])
        XCTAssertEqual(written, [])
    }
}
