import AppKit
import XCTest
@testable import SpinnetHost

final class MenuGlassTests: XCTestCase {
    private func contrast(_ a: CGFloat, _ b: CGFloat) -> CGFloat { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

    func testTheHubsTintIsThickUnderALightSubjectAndKeepsItsSubjectAtThreeToOne() {
        let light = RadialMenuView.hubTintDepth(subject: 0.9, fill: 0.12, dark: false)
        XCTAssertGreaterThanOrEqual(light, 0.85)
        XCTAssertGreaterThanOrEqual(contrast(0.9, light * 0.12 + (1 - light) * 0.94), 3 - 0.001)

        let dark = RadialMenuView.hubTintDepth(subject: 0.02, fill: 0.85, dark: false)
        XCTAssertEqual(dark, 0.65, accuracy: 0.001, "a dark subject on a light fill keeps thinner glass")
        XCTAssertGreaterThanOrEqual(contrast(0.02, dark * 0.85 + (1 - dark) * 0.04), 3)
        XCTAssertEqual(RadialMenuView.hubTintDepth(subject: 0.02, fill: 0.85, dark: true), 0.72, accuracy: 0.001)
        XCTAssertEqual(RadialMenuView.hubTintDepth(subject: 0.7, fill: 0.3, dark: false), 0.85, accuracy: 0.001)

        XCTAssertEqual(RadialMenuView.hubTintDepth(subject: 0.2, fill: 0.003, dark: false), 0.94, accuracy: 0.001)
    }

    private func menu(glass: Bool) -> RadialMenuView {
        let view = RadialMenuView(slots: Array(repeating: MenuSlotPresentation.empty, count: 6), mode: .runtime)
        view.usesLiquidGlass = glass
        view.drawsOverGlass = glass
        return view
    }

    private func point(in view: RadialMenuView, radius: CGFloat, degrees: CGFloat = 0) -> CGPoint {
        let angle = degrees * .pi / 180
        return CGPoint(x: view.bounds.midX + sin(angle) * radius, y: view.bounds.midY + cos(angle) * radius)
    }

    func testTheGlassFillsTheGuttersAndTheRingRoundTheHub() {
        let view = menu(glass: true)
        let shape = view.glassShape
        let layout = view.geometryLayout
        XCTAssertTrue(shape.contains(point(in: view, radius: layout.itemCenterRadius, degrees: 30)), "a gutter")
        XCTAssertTrue(shape.contains(point(in: view, radius: view.hubRadius + 2)), "the ring round the Hub")
        XCTAssertTrue(shape.contains(point(in: view, radius: view.hubRadius - 2)), "the Hub")
        XCTAssertFalse(shape.contains(point(in: view, radius: layout.outerRadius + 4)))
    }

    func testTheLiquidGlassIsOnePaneCutToTheGlassShape() throws {
        guard #available(macOS 26.0, *) else { throw XCTSkip("Liquid Glass needs macOS 26") }
        let view = menu(glass: true)
        let glass = MenuLiquidGlassView(frame: view.bounds, cut: view.glassCut)
        XCTAssertTrue(glass.layer?.mask === view.glassCut)
        let panes = glass.subviews.compactMap { $0 as? NSGlassEffectView }
        XCTAssertEqual(panes.count, 1)
        XCTAssertTrue(try XCTUnwrap(panes.first).frame.contains(glass.bounds.insetBy(dx: -40, dy: -40)))
    }

    func testTheGlassReachesOutUnderARaisedKey() {
        let view = menu(glass: true)
        let layout = view.geometryLayout
        view.updateRuntimeSelection(at: point(in: view, radius: layout.itemCenterRadius))
        XCTAssertTrue(view.glassShape.contains(point(in: view, radius: layout.outerRadius + 4)))
        XCTAssertFalse(view.glassShape.contains(point(in: view, radius: layout.outerRadius + 4, degrees: 180)))
    }
}
