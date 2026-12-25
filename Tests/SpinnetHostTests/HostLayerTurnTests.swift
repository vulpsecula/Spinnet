import AppKit
import SpinnetWindowing
import QuartzCore
import XCTest
@testable import SpinnetCore
@testable import SpinnetHost

/// Spins and disclosure carets turn about the glyph's centre: AppKit anchors
/// a layer-backed view's layer at its origin, where `transform.rotation.z`
/// swings the glyph around a corner (the Library refresh spin did).
@MainActor
final class HostLayerTurnTests: XCTestCase {
    /// Test processes running at the same time share the saved Reduce Motion
    /// setting, and nothing spins while another class has it on. An argument
    /// default outranks it in this process only.
    private var arguments: [String: Any] = [:]

    override func setUp() {
        super.setUp()
        arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(arguments.merging([HostStyle.reduceMotionDefaultsKey: false]) { $1 },
                                                forName: UserDefaults.argumentDomain)
    }

    override func tearDown() {
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        super.tearDown()
    }

    func testEveryTurnKeepsTheLayersCentreInPlace() throws {
        let view = HostTurningView(frame: NSRect(x: 0, y: 0, width: 16, height: 12))
        let window = mount(view)
        defer { window.close() }
        view.spin(period: 1, forKey: "spin")
        view.turn(from: .pi, to: 0, duration: 0.24, forKey: "caret")
        for key in ["spin", "caret"] {
            let animation = try XCTUnwrap(view.layer?.animation(forKey: key) as? CAKeyframeAnimation)
            let values = try XCTUnwrap(animation.values as? [NSValue])
            XCTAssertGreaterThanOrEqual(values.count, 9, key)
            try assertKeepsCentre(view, key: key)
        }
        XCTAssertEqual((view.layer?.animation(forKey: "spin") as? CAKeyframeAnimation)?.repeatCount, .infinity)
        try assertSpinsClockwiseAboutItsCentre(view)
    }

    /// A turn asked for before the view has a size or a window waits for
    /// them, and a later resize rebuilds it about the new centre in phase.
    func testATurnFollowsTheViewsGeometry() throws {
        let view = HostTurningView(frame: .zero)
        view.spin(period: 1, forKey: "spin")
        XCTAssertTrue(view.isTurning(forKey: "spin"))
        XCTAssertNil(view.layer?.animation(forKey: "spin"), "No keyframes before the geometry is known")
        let window = mount(view)
        defer { window.close() }
        XCTAssertNil(view.layer?.animation(forKey: "spin"), "No keyframes for an empty view")
        view.frame = NSRect(x: 4, y: 4, width: 20, height: 20)
        try assertSpinsClockwiseAboutItsCentre(view)
        let begin = try XCTUnwrap(view.layer?.animation(forKey: "spin")).beginTime
        view.setFrameSize(NSSize(width: 30, height: 18))
        try assertSpinsClockwiseAboutItsCentre(view)
        XCTAssertEqual(try XCTUnwrap(view.layer?.animation(forKey: "spin")).beginTime, begin, accuracy: 0.001,
                       "The rebuilt spin keeps its phase")
        view.stopTurning(forKey: "spin")
        XCTAssertNil(view.layer?.animation(forKey: "spin"))
        XCTAssertFalse(view.isTurning(forKey: "spin"))
    }

    func testTheLibraryRefreshSpinsAboutItsCentre() throws {
        let button = PluginLibraryToolButton(icon: .rotateCw, label: "Refresh", size: 28)
        button.spins = true
        let window = mount(button, size: NSSize(width: 28, height: 28))
        defer { window.close() }
        let glyph = try XCTUnwrap(allViews(in: button).first { $0.layer?.animation(forKey: "spin") != nil })
        try assertSpinsClockwiseAboutItsCentre(glyph)
        button.spins = false
        XCTAssertNil(glyph.layer?.animation(forKey: "spin"))
    }

    /// The toast spinner starts before the chip lays it out.
    func testTheToastSpinnerSpinsAboutItsCentre() throws {
        let spinner = HostToastSpinner()
        spinner.isAnimating = true
        let window = mount(spinner, size: NSSize(width: HostToastSpinner.side, height: HostToastSpinner.side))
        defer { window.close() }
        try assertSpinsClockwiseAboutItsCentre(spinner)
    }

    /// The first Marketplace refresh spin starts while the Marketplace is
    /// being shown, before its refresh button was ever laid out. It still
    /// turns about the glyph's centre and clockwise on screen once laid out.
    func testTheFirstSpinAfterSwitchingToMarketplaceTurnsAboutTheGlyphsCentre() throws {
        let name = "test-marketplace-spin.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let controller = SettingsWindowController(editor: try makeEditor(), defaults: defaults)
        defer { controller.close() }
        let repositories = controller.model.pluginRepositories
        repositories.listReleases = { _, _ in PluginRepositoryListing(plugins: [], isTruncated: false) }
        repositories.runListingInBackground = { _ in }  // The listing stays loading.
        controller.select(page: .menu)
        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        controller.model.pluginsPanelTab = .marketplace
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        root.layoutSubtreeIfNeeded()

        let button = try XCTUnwrap(allViews(in: root).compactMap { $0 as? MarketplaceRefreshToolButton }.first)
        XCTAssertTrue(button.spins)
        let glyph = try XCTUnwrap(allViews(in: button).first { $0.layer?.animation(forKey: "spin") != nil })
        try assertSpinsClockwiseAboutItsCentre(glyph)
    }

    /// The user's path: switch to Marketplace, let it load, then press
    /// Refresh. Its first spin turns about the glyph's centre, clockwise.
    func testTheFirstRefreshPressAfterSwitchingToMarketplaceSpinsAboutTheGlyphsCentre() throws {
        let name = "test-marketplace-refresh.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let controller = SettingsWindowController(editor: try makeEditor(), defaults: defaults)
        defer { controller.close() }
        let repositories = controller.model.pluginRepositories
        repositories.listReleases = { _, _ in PluginRepositoryListing(plugins: [], isTruncated: false) }
        repositories.runListingInBackground = { $0() }
        repositories.deliver = { $0() }
        controller.select(page: .menu)
        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        controller.model.pluginsPanelTab = .marketplace
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        root.layoutSubtreeIfNeeded()
        let button = try XCTUnwrap(allViews(in: root).compactMap { $0 as? MarketplaceRefreshToolButton }.first)
        XCTAssertFalse(button.spins, "Loaded: nothing spins yet")

        repositories.runListingInBackground = { _ in }  // The refresh stays loading.
        button.performClick(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(button.spins)
        let glyph = try XCTUnwrap(allViews(in: button).first { $0.layer?.animation(forKey: "spin") != nil })
        try assertSpinsClockwiseAboutItsCentre(glyph)
    }

    /// The spin follows the glyph's geometry and on-screen orientation as
    /// they are now, whenever it started.
    private func assertKeepsCentre(_ view: NSView, key: String) throws {
        view.window?.displayIfNeeded()
        let layer = try XCTUnwrap(view.layer)
        let animation = try XCTUnwrap(layer.animation(forKey: key) as? CAKeyframeAnimation, key)
        let centre = layer.turningCentre
        for value in try XCTUnwrap(animation.values as? [NSValue]) {
            let moved = centre.applying(CATransform3DGetAffineTransform(value.caTransform3DValue))
            XCTAssertEqual(moved.x, centre.x, accuracy: 0.001, key)
            XCTAssertEqual(moved.y, centre.y, accuracy: 0.001, key)
        }
    }

    private func mount(_ view: NSView, size: NSSize? = nil) -> NSWindow {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 120, height: 80), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = HostView()
        window.contentView = root
        if let size { view.frame = NSRect(origin: NSPoint(x: 10, y: 10), size: size) }
        root.addSubview(view)
        root.layoutSubtreeIfNeeded()
        return window
    }

    private func assertSpinsClockwiseAboutItsCentre(_ view: NSView, file: StaticString = #filePath, line: UInt = #line) throws {
        view.window?.displayIfNeeded()
        let layer = try XCTUnwrap(view.layer, file: file, line: line)
        XCTAssertEqual(layer.bounds.size, view.bounds.size, file: file, line: line)
        XCTAssertFalse(layer.bounds.isEmpty, file: file, line: line)
        let animation = try XCTUnwrap(layer.animation(forKey: "spin") as? CAKeyframeAnimation, file: file, line: line)
        let values = try XCTUnwrap(animation.values as? [NSValue], file: file, line: line)
        let centre = layer.turningCentre
        for value in values {
            let moved = centre.applying(CATransform3DGetAffineTransform(value.caTransform3DValue))
            XCTAssertEqual(moved.x, centre.x, accuracy: 0.001, "Turns about the glyph's centre", file: file, line: line)
            XCTAssertEqual(moved.y, centre.y, accuracy: 0.001, "Turns about the glyph's centre", file: file, line: line)
        }
        // Clockwise on screen: a negative angle where y points up, positive
        // where the layer tree flips it.
        let step = CATransform3DGetAffineTransform(values[1].caTransform3DValue)
        let angle = atan2(step.b, step.a)
        let flipped = layer.superlayer?.contentsAreFlipped() ?? false
        XCTAssertEqual(angle < 0, !flipped, "Turns clockwise on screen", file: file, line: line)
    }

    func testNoLayerTurnsAboutItsOrigin() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/SpinnetHost")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var offenders: [String] = []
        for case let url as URL in files where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            for (number, line) in text.components(separatedBy: "\n").enumerated()
            where line.contains("Animation(keyPath: \"transform.rotation") {
                offenders.append("\(url.lastPathComponent):\(number + 1)")
            }
        }
        XCTAssertEqual(offenders, [], "Turn views with HostTurningView, which turns about the centre")
    }

    private func allViews(in view: NSView) -> [NSView] { [view] + view.subviews.flatMap(allViews) }
}
