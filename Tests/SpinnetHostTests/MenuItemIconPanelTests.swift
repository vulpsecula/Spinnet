import AppKit
import SpinnetCore
import SpinnetTestSupport
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

@MainActor
final class MenuItemIconPanelTests: XCTestCase {
    private var changes: [(icon: MenuItemOwnIcon?, color: MenuItemIconColor?)] = []

    override class func setUp() {
        super.setUp()
        _ = NSApplication.shared
    }

    private func panel(icon: MenuItemOwnIcon? = nil, color: MenuItemIconColor? = nil,
                       defaultIcon: MenuItemIcon = MenuItemIcon(symbolName: "music.note"),
                       offers: [MenuItemIcon.Offer] = []) -> MenuItemIconPanel {
        let panel = MenuItemIconPanel(
            state: MenuItemIconState(icon: icon, color: color, defaultIcon: defaultIcon, offers: offers),
            onChooseFile: {}, onChange: { self.changes.append(($0, $1)) }
        )
        let window = HostWindow(contentRect: NSRect(origin: .zero, size: panel.intrinsicContentSize), styleMask: [.borderless],
                                backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = panel
        addTeardownBlock { @MainActor in window.close() }
        panel.layoutSubtreeIfNeeded()
        return panel
    }

    private func all<View: NSView>(_ type: View.Type, in view: NSView) -> [View] {
        guard !view.isHidden else { return [] }
        return (view as? View).map { [$0] } ?? view.subviews.flatMap { all(type, in: $0) }
    }

    private func button(_ name: String, in panel: NSView) throws -> NSButton {
        panel.layoutSubtreeIfNeeded()
        return try XCTUnwrap(all(NSButton.self, in: panel).first { $0.accessibilityLabel() == name || $0.title == name }, name)
    }

    private func grid(of panel: MenuItemIconPanel) throws -> MenuItemIconGrid {
        try XCTUnwrap(panel.subviews.compactMap { $0 as? MenuItemIconGrid }.first)
    }

    private func titles(of panel: MenuItemIconPanel) throws -> [String] {
        try XCTUnwrap(panel.subviews.compactMap { $0 as? CapsuleSegmentedControl }.first).titles
    }

    func testTheLucideLibraryIsWholeSmallAndDrawable() throws {
        let entries = LucideLibrary.entries()
        XCTAssertEqual(entries.count, 2212)
        XCTAssertEqual(Set(entries.map(\.icon.name)).count, entries.count)
        for entry in entries {
            XCTAssertNotNil(entry.icon.outline(size: 24), entry.icon.name)
            XCTAssertNotNil(MenuItemIconGroup(rawValue: entry.group), entry.icon.name)
            XCTAssertTrue(MenuItemOwnIcon.isLucideName(entry.icon.name), entry.icon.name)
        }
        let file = TestRepository.root.appendingPathComponent("Sources/SpinnetHost/Resources/LucideIcons.deflate")
        XCTAssertLessThan(try Data(contentsOf: file).count, 200_000)
        XCTAssertEqual(LucideLibrary.icon(named: "rocket"), entries.first { $0.icon.name == "rocket" }?.icon)
        XCTAssertNil(LucideLibrary.icon(named: "no-such-icon"))
        XCTAssertNil(MenuItemIcon(ownIcon: .lucide("no-such-icon")), "The default icon shows instead")
    }

    func testNoOfferedSymbolIsReservedForAppleProducts() throws {
        let list = URL(fileURLWithPath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/symbol_restrictions.strings")
        guard let reserved = NSDictionary(contentsOf: list) as? [String: String] else { throw XCTSkip("This macOS has no list") }
        XCTAssertEqual(MenuItemIconPicker.catalog.map(\.name).filter { reserved[$0] != nil }, [])
        XCTAssertEqual(Set(MenuItemIconPicker.catalog.map(\.name)).count, MenuItemIconPicker.catalog.count)
        XCTAssertEqual(Set(MenuItemIconPicker.catalog.map(\.group)), Set(MenuItemIconGroup.allCases).subtracting([.common]))
    }

    func testThePanelOpensOnThePageOfTheIcon() {
        let picture = MenuItemIcon(picture: .init(url: URL(fileURLWithPath: "/a.png"), darkURL: nil, isTemplate: false))
        XCTAssertEqual(panel().page, .symbols)
        XCTAssertEqual(panel(icon: "star").page, .symbols)
        XCTAssertEqual(panel(icon: .lucide("rocket")).page, .lucide)
        XCTAssertEqual(panel(icon: .picture(String(repeating: "a", count: 64) + ".png")).page, .images)
        XCTAssertEqual(panel(defaultIcon: picture).page, .symbols)
    }

    func testTheChosenIconIsOnViewAndOnlyCellsOnViewExist() throws {
        let panel = panel(icon: .lucide("zoom-out"))
        XCTAssertTrue(try button("zoom-out", in: panel).isAccessibilitySelected())
        XCTAssertLessThan(all(NSButton.self, in: try grid(of: panel)).count, 200)
    }

    func testSearchCountsBothSetsAndOffersTheOther() throws {
        let panel = panel()
        XCTAssertEqual(try titles(of: panel), ["SF Symbols", "Lucide", "Images"])
        panel.show(page: .symbols)
        panel.show(query: "time")
        let grid = try grid(of: panel)
        XCTAssertEqual(grid.sections.map(\.title), ["Matches for “time”"])
        XCTAssertEqual(try titles(of: panel)[0], "SF Symbols \(grid.sections[0].choices.count)")
        XCTAssertTrue(grid.sections[0].choices.contains { $0.name == "clock" }, "Found by what it shows")

        panel.show(query: "zodiac")
        XCTAssertEqual(try titles(of: panel)[0], "SF Symbols 0")
        XCTAssertTrue(grid.isHidden)
        let count = try XCTUnwrap(titles(of: panel)[1].split(separator: " ").last)
        try button("Show \(count) in Lucide", in: panel).performClick(nil)
        XCTAssertEqual(panel.page, .lucide)
        XCTAssertFalse(grid.isHidden)

        panel.show(query: "")
        XCTAssertEqual(try titles(of: panel), ["SF Symbols", "Lucide", "Images"])
    }

    func testAnIconStandsUprightInTheGrid() throws {
        let panel = panel(icon: .lucide("arrow-up"))
        let cell = try button("arrow-up", in: panel)
        let bitmap = try XCTUnwrap(cell.bitmapImageRepForCachingDisplay(in: cell.bounds))
        cell.cacheDisplay(in: cell.bounds, to: bitmap)
        func width(_ fraction: CGFloat) -> Int {
            let row = Int(CGFloat(bitmap.pixelsHigh) * fraction)
            let middle = bitmap.pixelsWide / 4..<bitmap.pixelsWide * 3 / 4
            return middle.filter { (bitmap.colorAt(x: $0, y: row)?.alphaComponent ?? 0) > 0.5 }.count
        }
        XCTAssertGreaterThan(width(0.44), width(0.6), "The arrow's head is above its shaft")
    }

    func testAGroupFiltersBothSets() throws {
        let panel = panel()
        panel.show(page: .symbols)
        panel.show(group: 1 + MenuItemIconGroup.allCases.firstIndex(of: .development)!)
        XCTAssertEqual(try grid(of: panel).sections.map(\.title), ["Development"])
        panel.show(page: .lucide)
        XCTAssertEqual(try grid(of: panel).sections.map(\.title), ["Development"])
    }

    func testAColourRecoloursTheIconsAndResetClearsBoth() throws {
        let panel = panel()
        let reset = try button("Reset Icon and Color", in: panel)
        XCTAssertFalse(reset.isEnabled)
        try button("Purple", in: panel).performClick(nil)
        XCTAssertEqual(try grid(of: panel).color, .purple)
        XCTAssertTrue(reset.isEnabled)
        try button("heart", in: panel).performClick(nil)
        XCTAssertEqual(changes.last?.icon, "heart")
        XCTAssertEqual(changes.last?.color, .purple)
        reset.performClick(nil)
        XCTAssertNil(try XCTUnwrap(changes.last).icon)
        XCTAssertNil(try XCTUnwrap(changes.last).color)
        XCTAssertFalse(reset.isEnabled)
    }

    func testThePanelKeepsItsHeightAndHidesTheColoursOnTheImagesPage() throws {
        let panel = panel()
        let size = panel.intrinsicContentSize
        panel.show(page: .images)
        XCTAssertEqual(panel.intrinsicContentSize, size)
        XCTAssertTrue(try XCTUnwrap(panel.subviews.first { $0 is MenuItemIconColourRow }).isHidden)
        XCTAssertFalse(try XCTUnwrap(panel.subviews.compactMap { $0 as? SettingsCapsulePopUpButton }.first).isEnabled)
    }

    func testTheKeyboardMovesThroughTheGridAndChooses() throws {
        let panel = panel()
        let grid = try grid(of: panel)
        XCTAssertTrue(try XCTUnwrap(panel.window).makeFirstResponder(grid.focusTarget))
        func press(_ key: Int, _ code: UInt16) throws {
            let text = String(UnicodeScalar(UInt32(key))!)
            grid.focusTarget.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.window!.windowNumber,
                context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)))
        }
        try press(NSRightArrowFunctionKey, 124)
        try press(NSDownArrowFunctionKey, 125)
        try press(32, 49)
        XCTAssertEqual(changes.last?.icon, grid.sections[0].choices[9].icon)
        try press(NSEndFunctionKey, 119)
        try press(13, 36)
        XCTAssertEqual(changes.last?.icon, grid.sections.last?.choices.last?.icon)
        XCTAssertTrue(try button(try XCTUnwrap(grid.sections.last?.choices.last).name, in: panel).isAccessibilitySelected())
    }

    func testAnOfferedPictureIsCopiedUnlessItIsTheDefault() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IconPanel-\(UUID())")
        let previous = MenuItemIconPictures.current
        MenuItemIconPictures.current = MenuItemIconPictures(directory: folder)
        addTeardownBlock { @MainActor in
            MenuItemIconPictures.current = previous
            try? FileManager.default.removeItem(at: folder)
        }
        func finder(_ path: String) -> MenuItemIcon {
            MenuItemIcon(picture: .init(url: URL(fileURLWithPath: path), darkURL: nil, isTemplate: false, isFinderIcon: true))
        }
        let own = finder("/System/Library/CoreServices/Finder.app"), other = finder("/System/Applications/Calculator.app")
        let panel = panel(defaultIcon: own, offers: [.init(title: "Finder", icon: own), .init(title: "Calculator", icon: other)])
        panel.show(page: .images)
        XCTAssertTrue(try button("Finder", in: panel).isAccessibilitySelected())
        try button("Calculator", in: panel).performClick(nil)
        let name = try XCTUnwrap(changes.last?.icon?.pictureName)
        XCTAssertEqual(MenuItemIconPictures.current?.title(of: name), "Calculator")
        XCTAssertEqual(MenuItemIconPictures.current?.names, [name])
        try button("Finder", in: panel).performClick(nil)
        XCTAssertNil(try XCTUnwrap(changes.last).icon)
    }

    func testAColourTintsSingleColourIconsOnly() throws {
        XCTAssertEqual(MenuItemIcon(symbolName: "star").colored(.red).color, .red)
        let picture = MenuItemIcon(picture: .init(url: URL(fileURLWithPath: "/a.png"), darkURL: nil, isTemplate: false))
        XCTAssertNil(picture.colored(.red).color)
        let mark = MenuItemIcon(picture: .init(url: URL(fileURLWithPath: "/a.png"), darkURL: nil, isTemplate: true))
        XCTAssertEqual(mark.colored(.red).color, .red)
    }

    func testTheMenuDrawsALucideIconInItsColour() throws {
        let icon = try XCTUnwrap(MenuItemIcon(ownIcon: .lucide("square"))).colored(.green)
        var slots = try (0..<4).map { try MenuPictures.slot($0, app: false) }
        let item = try XCTUnwrap(slots[0].item)
        slots[0] = MenuSlotPresentation(configuration: slots[0].configuration, item: MenuItemPresentation(
            configuration: item.configuration, primaryAction: item.primaryAction, alternateActions: item.alternateActions, icon: icon))
        let view = RadialMenuView(slots: slots)
        view.appearance = NSAppearance(named: .aqua)
        let drawn = try XCTUnwrap(view.menuIcon(at: 0))
        XCTAssertEqual(drawn.lucide?.name, "square")
        XCTAssertEqual(drawn.color, HostStyle.rgb(0x5F9843))
        XCTAssertNotNil(view.menuIconImage(at: 0))
    }

    func testCommonIconsComeFirstAndStayInTheirGroups() throws {
        let symbols = Set(MenuItemIconPicker.catalog.map(\.name)), lucide = Set(LucideLibrary.entries().map(\.icon.name))
        for (names, known) in [(MenuItemIconPicker.commonSymbols, symbols), (MenuItemIconPicker.commonLucideIcons, lucide)] {
            XCTAssertEqual(names.filter { !known.contains($0) }, [])
            XCTAssertEqual(Set(names).count, names.count)
            XCTAssertTrue((100...140).contains(names.count), "\(names.count)")
            XCTAssertEqual(names.filter { $0.hasSuffix(".fill") }, [])
        }
        for page in [MenuItemIconPanel.Page.symbols, .lucide] {
            let panel = panel()
            panel.show(page: page)
            panel.show(group: 0)
            let sections = try grid(of: panel).sections, names = sections.map { $0.choices.map(\.name) }
            XCTAssertEqual(sections.map(\.title).first, "Common")
            XCTAssertFalse(sections.map(\.title).contains("General"))
            XCTAssertEqual(Set(names[0]).subtracting(names.dropFirst().joined()), [])
            panel.show(group: 1)
            XCTAssertEqual(try grid(of: panel).sections.map { $0.choices.map(\.name) }, [names[0]])
            panel.show(group: 0)
            panel.show(query: "folder")
            let found = try grid(of: panel).sections[0].choices.map(\.name)
            XCTAssertEqual(Set(found).count, found.count, "Found once")
        }
    }

    func testTheNameShowsAtOnceAboveTheIcon() throws {
        let panel = panel()
        let hint = try XCTUnwrap(panel.subviews.compactMap { $0 as? MenuItemIconHint }.first)
        func text() -> String? { hint.isHidden ? nil : all(HostLabel.self, in: hint).first?.text }
        let star = try button("star", in: panel), heart = try button("heart", in: panel)
        star.pointerFeedback?.hovered = true
        XCTAssertEqual(text(), "star")
        XCTAssertLessThanOrEqual(hint.frame.maxY, panel.convert(star.bounds, from: star).minY)
        XCTAssertTrue(panel.bounds.contains(hint.frame))
        XCTAssertLessThan(abs(hint.frame.midX - panel.convert(star.bounds, from: star).midX), 12)
        heart.pointerFeedback?.hovered = true
        star.pointerFeedback?.hovered = false
        XCTAssertEqual(text(), "heart", "The icon left behind does not take the next one's name away")
        let grid = try grid(of: panel)
        grid.contentView.scroll(to: NSPoint(x: 0, y: 60))
        grid.reflectScrolledClipView(grid.contentView)
        XCTAssertNil(text())
        try button("Purple", in: panel).pointerFeedback?.hovered = true
        XCTAssertEqual(text(), "Purple")
        panel.show(page: .images)
        XCTAssertNil(text())
        XCTAssertNil(star.toolTip)
        XCTAssertNil(hint.hitTest(NSPoint(x: hint.frame.midX, y: hint.frame.midY)))
    }

    func testTheHostDrawsNoSymbolItself() throws {
        let program = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("SpinnetHost")
        guard FileManager.default.isExecutableFile(atPath: program.path) else { throw XCTSkip("No built Host") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Glyphs-\(UUID())")
        let previous = SymbolGlyphs.Store.shared
        SymbolGlyphs.Store.shared = .init(file: folder.appendingPathComponent("glyphs"), program: program)
        addTeardownBlock { @MainActor in
            SymbolGlyphs.Store.shared = previous
            try? FileManager.default.removeItem(at: folder)
        }
        let panel = panel()
        func pictures() throws -> [MenuItemIconChoice.Picture] { try grid(of: panel).sections.flatMap { $0.choices.map(\.picture) } }
        XCTAssertTrue(try pictures().allSatisfy { if case .pending = $0 { return true } else { return false } })
        let deadline = Date().addingTimeInterval(15)
        func areReady() throws -> Bool { try pictures().allSatisfy { if case .glyph = $0 { return true } else { return false } } }
        while try !areReady(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        XCTAssertTrue(try areReady())
        XCTAssertTrue(try self.grid(of: self.panel()).sections[0].choices.allSatisfy { if case .glyph = $0.picture { return true } else { return false } })
    }

    func testWithoutASecondHostThePanelDrawsTheSymbols() throws {
        let store = SymbolGlyphs.Store(file: URL(fileURLWithPath: "/nonexistent/glyphs"), program: URL(fileURLWithPath: "/usr/bin/false"))
        let failed = expectation(description: "The drawing failed")
        guard case .drawing = store.glyphs(onChange: { failed.fulfill() }) else { return XCTFail("Nothing draws") }
        wait(for: [failed], timeout: 10)
        guard case .unavailable = store.glyphs(onChange: {}) else { return XCTFail("The panel would stay empty") }
    }

    func testChangingPagesMovesNothingAroundThePage() throws {
        let panel = panel()
        let field = try XCTUnwrap(panel.subviews.compactMap { $0 as? SettingsSearchRow }.first)
        let groups = try XCTUnwrap(panel.subviews.compactMap { $0 as? SettingsCapsulePopUpButton }.first)
        let pages = try XCTUnwrap(panel.subviews.compactMap { $0 as? CapsuleSegmentedControl }.first)
        func frames() -> [NSRect] {
            panel.layoutSubtreeIfNeeded()
            return [panel.frame, field.frame, groups.frame, pages.frame]
        }
        let before = frames()
        for page in [MenuItemIconPanel.Page.images, .lucide, .images, .symbols] {
            panel.show(page: page)
            XCTAssertEqual(frames(), before)
            XCTAssertFalse(groups.isHidden)
            XCTAssertEqual(groups.isEnabled, page != .images)
        }
        for index in 0...MenuItemIconGroup.allCases.count {
            panel.show(group: index)
            XCTAssertEqual(frames(), before)
        }
        panel.show(query: "arrow")
        XCTAssertEqual(frames(), before, "Typing does not move the field")
    }

    func testTheKeyboardShowsTheNameOfAPicture() throws {
        let icon = MenuItemIcon(symbolName: "star")
        let panel = panel(offers: (1...40).map { .init(title: "Picture \($0)", icon: icon) })
        panel.show(page: .images)
        panel.layoutSubtreeIfNeeded()
        let hint = try XCTUnwrap(panel.subviews.compactMap { $0 as? MenuItemIconHint }.first)
        let window = try XCTUnwrap(panel.window)
        let tab = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                 windowNumber: window.windowNumber, context: nil, characters: "\t",
                                                 charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
        NSApplication.shared.postEvent(tab, atStart: true)
        _ = NSApp.nextEvent(matching: .keyDown, until: Date(), inMode: .default, dequeue: true)
        for name in ["Picture 1", "Picture 38"] {
            let tile = try button(name, in: panel)
            tile.refusesFirstResponder = false
            XCTAssertTrue(window.makeFirstResponder(tile))
            panel.layoutSubtreeIfNeeded()
            XCTAssertFalse(hint.isHidden, name)
            XCTAssertEqual(all(HostLabel.self, in: hint).first?.text, name)
            XCTAssertLessThanOrEqual(hint.frame.maxY, panel.convert(tile.bounds, from: tile).minY)
        }
        window.makeFirstResponder(nil)
        XCTAssertTrue(hint.isHidden)
    }

    private func shownGroup(of panel: MenuItemIconPanel) throws -> String {
        let groups = try XCTUnwrap(panel.subviews.compactMap { $0 as? SettingsCapsulePopUpButton }.first)
        return groups.shownTitle?(groups.selectedIndex) ?? ""
    }

    func testThePanelOpensOnCommonOrTheGroupOfItsIcon() throws {
        let cases: [(MenuItemOwnIcon?, String)] = [
            (nil, "Common"), ("star", "Common"), (.lucide("heart"), "Common"),
            ("creditcard.fill", MenuItemIconPicker.catalog.first { $0.name == "creditcard.fill" }?.group.title ?? "missing"),
            (.lucide("rocket"), LucideLibrary.entries(named: ["rocket"]).first.flatMap { MenuItemIconGroup(rawValue: $0.group)?.title } ?? "missing")
        ]
        for (icon, group) in cases {
            let panel = panel(icon: icon), grid = try grid(of: panel)
            XCTAssertEqual(try shownGroup(of: panel), group)
            XCTAssertEqual(grid.sections.map(\.title), [group])
            if let icon {
                XCTAssertTrue(grid.sections[0].choices.contains { $0.icon == icon })
                let name = panel.page == .symbols ? icon.symbolNameForTests : icon.lucideNameForTests
                XCTAssertNotEqual(try button(name, in: panel).visibleRect, .zero, "\(name) is on view")
            }
            panel.show(page: panel.page == .symbols ? .lucide : .symbols)
            XCTAssertEqual(try shownGroup(of: panel), "Common", "The other set has no chosen icon")
            panel.show(group: 0)
            XCTAssertGreaterThan(grid.sections.count, 5)
        }
    }

    func testAClosedPanelLeavesNoIconsBehind() throws {
        weak var closed: MenuItemIconPanel?
        weak var closedGrid: MenuItemIconGrid?
        try autoreleasepool {
            let panel = panel()
            panel.layoutSubtreeIfNeeded()
            for page in [MenuItemIconPanel.Page.symbols, .lucide] {
                panel.show(page: page)
                panel.show(group: 0)
                panel.show(query: "arrow")
                panel.show(query: "")
            }
            closed = panel
            closedGrid = try grid(of: panel)
            panel.window?.contentView = nil
            panel.removeFromSuperview()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertNil(closed)
        XCTAssertNil(closedGrid)
    }

    func testASearchCoversEveryGroupAndLeavesTheGroupAlone() throws {
        for page in [MenuItemIconPanel.Page.symbols, .lucide] {
            let panel = panel(), grid = try grid(of: panel)
            panel.show(page: page)
            let common = grid.sections[0].choices.count
            panel.show(query: "arrow")
            XCTAssertEqual(try shownGroup(of: panel), "All")
            let found = grid.sections[0].choices.count
            XCTAssertGreaterThan(found, 20)
            panel.show(group: 1)
            XCTAssertEqual(try shownGroup(of: panel), "Common")
            XCTAssertLessThan(grid.sections.first?.choices.count ?? 0, found)
            panel.show(query: "arrows")
            XCTAssertEqual(try shownGroup(of: panel), "Common", "Typing on keeps the group picked for this search")
            panel.show(query: "")
            XCTAssertEqual(try shownGroup(of: panel), "Common")
            XCTAssertEqual(grid.sections[0].choices.count, common)
            panel.show(group: 0)
            panel.show(query: "arrow")
            panel.show(query: "")
            XCTAssertEqual(try shownGroup(of: panel), "All")
        }
    }
}

private extension MenuItemOwnIcon {
    var symbolNameForTests: String { if case let .symbol(name) = self { return name } else { return "" } }
    var lucideNameForTests: String { if case let .lucide(name) = self { return name } else { return "" } }
}
