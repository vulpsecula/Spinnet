import AppKit
import QuartzCore
import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

/// Main-thread cost of the Settings Menu page's common interactions, printed
/// for diagnosis. Runs only with `SPINNET_PERF_PROBE=1` and the board's
/// Plugins installed (a SpinnetPlugins checkout beside this repository).
@MainActor
final class SettingsPerformanceProbeTests: XCTestCase {
    override func setUp() async throws {
        guard ProcessInfo.processInfo.environment["SPINNET_PERF_PROBE"] == "1" else {
            throw XCTSkip("Set SPINNET_PERF_PROBE=1 to measure the Settings Menu page")
        }
        _ = NSApplication.shared
    }

    func testMenuPageInteractions() throws {
        let controller = try makeController()
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        window.setFrame(NSRect(x: 80, y: 80, width: 1280, height: 800), display: true)
        window.orderFront(nil)
        let content = try XCTUnwrap(window.contentView)
        settle(content)

        report("page switch", (0..<6).map { index in
            measure(content) { controller.select(page: index % 2 == 0 ? .general : .menu) }
        })
        controller.select(page: .menu)
        settle(content)

        let cards = views(PluginLibraryRowView.self, in: content)
        report("library card hover (\(cards.count) cards)", cards.flatMap { card -> [Double] in
            let event = enterExit(.mouseEntered, in: window)
            let exit = enterExit(.mouseExited, in: window)
            return [measure(content) { card.mouseEntered(with: event) }, measure(content) { card.mouseExited(with: exit) }]
        })

        if let menu = views(RadialMenuView.self, in: content).first {
            let centre = NSPoint(x: menu.bounds.midX, y: menu.bounds.midY)
            let radius = menu.geometryLayout.itemCenterRadius
            report("Menu hover across Slots", (0..<32).map { step in
                let angle = CGFloat(step) * .pi / 8
                let point = menu.convert(NSPoint(x: centre.x + sin(angle) * radius, y: centre.y + cos(angle) * radius), to: nil)
                let event = NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [], timestamp: 0,
                                               windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                               clickCount: 0, pressure: 0)!
                return measure(content) { menu.mouseMoved(with: event) }
            })
        }

        if let scroll = views(NSScrollView.self, in: content).max(by: { $0.documentView?.frame.height ?? 0 < $1.documentView?.frame.height ?? 0 }),
           let document = scroll.documentView, document.frame.height > scroll.contentSize.height {
            let travel = document.frame.height - scroll.contentSize.height
            report("library scroll step", (0..<24).map { step in
                measure(content) {
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: travel * CGFloat(step % 12) / 11))
                    scroll.reflectScrolledClipView(scroll.contentView)
                }
            })
        }

        report("live resize step", (0..<20).map { step in
            measure(content) {
                window.setFrame(NSRect(x: 80, y: 80, width: 1280 - CGFloat(step % 10) * 12, height: 800), display: true)
            }
        })
    }

    // MARK: - Support

    private func makeController() throws -> SettingsWindowController {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folders = [
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("SpinnetPlugins/Plugins"),
            home.appendingPathComponent("Library/Application Support/Spinnet Dev/Plugins", isDirectory: true)
        ]
        var packages: [String: PluginPackage] = [:]
        for folder in folders {
            for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            where url.pathExtension == "spinnetplugin" {
                if let package = try? PluginManifestLoader.load(packageAt: url), packages[package.manifest.id.rawValue] == nil {
                    packages[package.manifest.id.rawValue] = package
                }
            }
        }
        guard packages.count >= 8 else { throw XCTSkip("The board's Plugins are not installed") }
        let registry = PluginRegistry()
        for package in packages.values.sorted(by: { $0.manifest.id.rawValue < $1.manifest.id.rawValue }) {
            try? registry.register(package)
        }
        let editor = HostConfigurationEditor(registry: registry, configuration: try HostConfiguration(
            actions: [], menu: MenuConfiguration(slots: Array(repeating: .empty, count: 8))))
        let controller = SettingsWindowController(editor: editor)
        let ids = packages.keys.sorted().filter { $0 != "com.spinnet.external.spotify" }
        for (index, id) in ids.prefix(8).enumerated() {
            _ = controller.model.menuEditor.placePreset(pluginID: id, at: index)
            if controller.model.menuEditor.editingMenuIndex != nil { controller.model.menuEditor.cancelPresetSetup() }
        }
        controller.select(page: .menu)
        return controller
    }

    /// Milliseconds for `body` plus the layout, display and commit it causes.
    private func measure(_ content: NSView, _ body: () -> Void) -> Double {
        let start = CACurrentMediaTime()
        body()
        content.layoutSubtreeIfNeeded()
        content.displayIfNeeded()
        CATransaction.flush()
        let elapsed = (CACurrentMediaTime() - start) * 1000
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        return elapsed
    }

    private func settle(_ content: NSView) {
        content.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        content.displayIfNeeded()
    }

    private func report(_ name: String, _ samples: [Double]) {
        guard !samples.isEmpty else { return print("PERF \(name): no samples") }
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2], worst = sorted.last ?? 0
        print(String(format: "PERF %@: n=%d median=%.1fms p90=%.1fms max=%.1fms", name, samples.count, median,
                     sorted[min(sorted.count - 1, sorted.count * 9 / 10)], worst))
    }

    private func views<V: NSView>(_ type: V.Type, in view: NSView) -> [V] {
        ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    private func enterExit(_ type: NSEvent.EventType, in window: NSWindow) -> NSEvent {
        NSEvent.enterExitEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                               trackingNumber: 0, userData: nil)!
    }
}
