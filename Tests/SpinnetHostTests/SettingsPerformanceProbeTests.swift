import AppKit
import QuartzCore
import SpinnetCore
import SpinnetTestSupport
import SpinnetWindowing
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
        let content = try show(controller), window = try XCTUnwrap(content.window)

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

    /// The Menu under a moving pointer, on both pages and in both languages:
    /// what one event costs up to its commit, and how much of the time the
    /// main thread is busy.
    func testMenuFollowsThePointer() throws {
        // As the app in front is run, which a test in the background is not.
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Measuring")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        for language in [InterfaceLanguage.english, .simplifiedChinese] {
            try HostLocalization.withLanguage(language) {
                let controller = try makeController()
                defer { controller.close() }
                let content = try show(controller)
                for page in [SettingsPage.menu, .appearance] {
                    controller.select(page: page)
                    settle(content)
                    let menu = try XCTUnwrap(views(RadialMenuView.self, in: content).first { !$0.isHiddenOrHasHiddenAncestor })
                    let window = try XCTUnwrap(content.window), radius = menu.geometryLayout.itemCenterRadius
                    var hovered = -1
                    let name = "\(language.rawValue) \(page)"
                    try atDisplayRate("\(name) sweep", seconds: 2.5) { time in
                        // Round the ring in 1.6 s, five Slots and more a second.
                        let angle = CGFloat(time) / 1.6 * 2 * .pi
                        let point = menu.convert(NSPoint(x: menu.bounds.midX + sin(angle) * radius,
                                                         y: menu.bounds.midY + cos(angle) * radius), to: nil)
                        menu.mouseMoved(with: try XCTUnwrap(NSEvent.mouseEvent(
                            with: .mouseMoved, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                            context: nil, eventNumber: 0, clickCount: 0, pressure: 0)))
                        defer { hovered = menu.hoveredIndex ?? -1 }
                        return menu.hoveredIndex != hovered
                    }
                    if page == .menu {
                        let ids = controller.model.menuEditor.editorSlots.map(\.id)
                        var target = 0
                        try atDisplayRate("\(name) Slot drag", seconds: 2) { time in
                            let next = Int(time / 0.12) % ids.count
                            guard next != target else { return false }
                            target = next
                            menu.previewSlotMove(id: ids[0], to: next)
                            return true
                        }
                        menu.cancelSlotMovePreview()
                    } else {
                        let slider = try XCTUnwrap(views(MenuSizeSliderView.self, in: content).first)
                        slider.onEditingChanged?(true)
                        try atDisplayRate("\(name) Menu Size", seconds: 2) { time in
                            slider.nativeSlider.doubleValue = 100 + 50 * sin(time * 2)
                            slider.nativeSlider.sendAction(slider.nativeSlider.action, to: slider.nativeSlider.target)
                            return true
                        }
                        slider.onEditingChanged?(false)
                    }
                }
            }
        }
    }

    /// A Slot carried back and forth between the Menu and the Remove button,
    /// with its ghost: the ring closes over it and opens again every time.
    func testSlotCrossesTheMenusEdge() throws {
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Measuring")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        for language in [InterfaceLanguage.english, .simplifiedChinese] {
            try HostLocalization.withLanguage(language) {
                let controller = try makeController()
                defer { controller.close() }
                let content = try show(controller)
                controller.select(page: .menu)
                settle(content)
                let menu = try XCTUnwrap(views(RadialMenuView.self, in: content).first { !$0.isHiddenOrHasHiddenAncestor })
                let window = try XCTUnwrap(content.window), id = try XCTUnwrap(menu.editorSlots.first?.id)
                // From the Slot at the foot of the ring straight down.
                let source = menu.editorSlots.count / 2, radius = menu.geometryLayout.outerRadius
                func point(_ distance: CGFloat) -> NSPoint {
                    window.convertPoint(toScreen: menu.convert(NSPoint(x: menu.bounds.midX, y: menu.bounds.midY - distance), to: nil))
                }
                MenuDragGhost.begin(in: window, icon: nil, title: "Slot", at: point(radius * 0.7), followsPointer: false)
                menu.previewSlotMove(id: id, to: source)
                menu.onSlotDragPhase?(.moving)
                settle(content)
                for period in [1.2, 0.5, 0.25] {
                    var armed = menu.dragRemovalArmed
                    try atDisplayRate("\(language.rawValue) Slot over the edge, \(period) s a round", seconds: 3) { time in
                        menu.slotDragMoved(toScreen: point(radius * (1.05 + 0.4 * sin(time / period * 2 * .pi))))
                        defer { armed = menu.dragRemovalArmed }
                        return menu.dragRemovalArmed != armed
                    }
                }
                menu.cancelSlotMovePreview()
                menu.onSlotDragPhase?(nil)
                MenuDragGhost.current?.cancel(toScreen: nil)
            }
        }
    }

    /// A whole drag as the user makes it, several times over: the pointer
    /// rests on a Slot, carries it across the Menu to the Remove button, and
    /// goes back and forth without letting go. For each crossing the longest
    /// the main thread was busy at a stretch, whatever it was busy with.
    func testDragToTheRemoveButton() throws {
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Measuring")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        let controller = try makeController()
        defer { controller.close() }
        let content = try show(controller)
        controller.select(page: .menu)
        settle(content)
        let menu = try XCTUnwrap(views(RadialMenuView.self, in: content).first { !$0.isHiddenOrHasHiddenAncestor })
        let well = try XCTUnwrap(views(SlotRemoveWellView.self, in: content).first)
        let window = try XCTUnwrap(content.window), centre = NSPoint(x: menu.bounds.midX, y: menu.bounds.midY)
        let pasteboard = NSPasteboard(name: .init(UUID().uuidString))
        defer { pasteboard.releaseGlobally() }

        var stretches: [(at: TimeInterval, time: Double)] = []
        func timed(_ body: () throws -> Void) rethrows {
            let start = CACurrentMediaTime()
            try body()
            stretches.append((start, (CACurrentMediaTime() - start) * 1000))
        }

        for source in [3, 5, 1, 0, 3, 5] {
            let id = menu.editorSlots[source].id
            pasteboard.clearContents()
            pasteboard.setString(id.uuidString, forType: RadialMenuView.slotPasteboardType)
            let angle = CGFloat(source) / CGFloat(menu.editorSlots.count) * 2 * .pi, radius = menu.geometryLayout.itemCenterRadius
            let start = menu.convert(NSPoint(x: centre.x + sin(angle) * radius, y: centre.y + cos(angle) * radius), to: nil)
            let end = well.convert(NSPoint(x: well.bounds.midX, y: well.bounds.midY), to: nil)
            menu.mouseMoved(with: try XCTUnwrap(NSEvent.mouseEvent(
                with: .mouseMoved, location: start, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 0, pressure: 0)))
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))

            MenuDragGhost.begin(in: window, icon: nil, title: "Slot", at: window.convertPoint(toScreen: start), followsPointer: false)
            menu.previewSlotMove(id: id, to: source)
            menu.onSlotDragPhase?(.moving)
            let sender = SlotDraggingInfo(source: menu, pasteboard: pasteboard, location: start)
            var inside = true, crossings: [TimeInterval] = [], armed = false
            stretches = []
            // To the button in 0.35 s, a moment there, and back halfway.
            let began = CACurrentMediaTime(), legs = [0.35, 0.3, 0.2, 0.2, 0.2, 0.3, 0.2, 0.2]
            var next = began, legStart = began
            for (leg, time) in legs.enumerated() {
                while next < legStart + time {
                    // Awake, as the app in front is; an idle test runs slower.
                    while CACurrentMediaTime() < next { timed { RunLoop.main.run(mode: .default, before: .distantPast) } }
                    let share = CGFloat((next - legStart) / time)
                    let way: CGFloat = [share, 1, 1 - share, 0, share, 1, 1 - share, 0][leg]
                    let point = NSPoint(x: start.x + (end.x - start.x) * way, y: start.y + (end.y - start.y) * way)
                    let event = CACurrentMediaTime()
                    menu.slotDragMoved(toScreen: window.convertPoint(toScreen: point))
                    sender.draggingLocation = point
                    let isInside = menu.bounds.contains(menu.convert(point, from: nil))
                    if isInside { _ = inside ? menu.draggingUpdated(sender) : menu.draggingEntered(sender) } else if inside { menu.draggingExited(sender) }
                    inside = isInside
                    if menu.dragRemovalArmed != armed { armed.toggle(); crossings.append(event) }
                    CATransaction.flush()
                    stretches.append((event, (CACurrentMediaTime() - event) * 1000))
                    next = max(next + 1 / 120, CACurrentMediaTime())
                }
                legStart = next
            }
            for (index, crossing) in crossings.enumerated() {
                let after = stretches.filter { $0.at >= crossing && $0.at < crossing + 0.3 }
                let longest = after.map(\.time).max() ?? 0, all = after.map(\.time).reduce(0, +)
                print(String(format: "PERF Slot %d crossing %d (%@) at %.0f ms: longest %.1f ms, together %.1f ms, over 4 ms: ", source, index + 1,
                             index % 2 == 0 ? "off" : "on", (crossing - began) * 1000, longest, all)
                      + after.filter { $0.time > 4 }.map { String(format: "%.1f@%.0f", $0.time, ($0.at - crossing) * 1000) }.joined(separator: " "))
            }
            menu.cancelSlotMovePreview()
            menu.onSlotDragPhase?(nil)
            MenuDragGhost.current?.cancel(toScreen: nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        }
    }

    /// The Menu in Runtime Mode: what opening it costs, and a sweep.
    func testRuntimeModeMenu() throws {
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Measuring")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        let controller = try makeController()
        defer { controller.close() }
        let slots = controller.model.menuEditor.editorSlots.map(\.presentation)
        var openings: [Double] = []
        for opening in 0..<12 {
            let until = CACurrentMediaTime() + 0.2
            while CACurrentMediaTime() < until { RunLoop.main.run(mode: .default, before: .distantPast) }
            let start = CACurrentMediaTime()
            let menu = RadialMenuView(slots: slots, mode: .runtime)
            menu.applyAppearance(MenuAppearanceConfiguration())
            let window = HostWindow(contentRect: menu.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.ignoresMouseEvents = true
            window.contentView?.wantsLayer = true
            window.contentView?.addSubview(menu)
            window.orderFront(nil)
            window.displayIfNeeded()
            CATransaction.flush()
            openings.append((CACurrentMediaTime() - start) * 1000)
            defer { window.close() }
            guard opening == 11 else { continue }
            settle(menu)
            var raised = -1
            try atDisplayRate("Runtime Mode sweep", seconds: 2.5) { time in
                let angle = CGFloat(time) / 1.6 * 2 * .pi, radius = menu.geometryLayout.itemCenterRadius
                menu.updateRuntimeSelection(at: CGPoint(x: menu.bounds.midX + sin(angle) * radius, y: menu.bounds.midY + cos(angle) * radius))
                defer { raised = menu.selectedIndex ?? -1 }
                return menu.selectedIndex != raised
            }
        }
        report("Runtime Mode opening, first", [openings[0]])
        report("Runtime Mode opening", Array(openings.dropFirst()))
    }

    /// Runs `body` 120 times a second; it says whether it changed anything.
    /// Twice: once idling in between, for the share of its time the main
    /// thread is busy, and once awake, for what an event costs. An idle test
    /// is run on the efficiency cores, two to three times as slow as the
    /// ones the app in front gets.
    private func atDisplayRate(_ name: String, seconds: TimeInterval, _ body: @escaping (TimeInterval) throws -> Bool) throws {
        // Only one of these, and longer, to look at it with a profiler.
        let environment = ProcessInfo.processInfo.environment
        if let only = environment["SPINNET_PERF_ONLY"], !name.contains(only) { return }
        let seconds = environment["SPINNET_PERF_ONLY"] == nil ? seconds : 10
        var changes: [Double] = [], others: [Double] = []
        func event(_ start: TimeInterval) throws {
            let began = CACurrentMediaTime()
            let changed = try body(began - start)
            CATransaction.flush()
            let cost = (CACurrentMediaTime() - began) * 1000
            if changed { changes.append(cost) } else { others.append(cost) }
        }
        func pass(awake: Bool) throws {
            let start = CACurrentMediaTime()
            var next = start
            while next < start + seconds {
                while CACurrentMediaTime() < next {
                    RunLoop.main.run(mode: .default, before: awake ? .distantPast : Date(timeIntervalSinceNow: next - CACurrentMediaTime()))
                }
                try event(start)
                next = max(next + 1 / 120, CACurrentMediaTime())
            }
        }
        let start = CACurrentMediaTime(), busy = threadSeconds()
        try pass(awake: false)
        let share = (threadSeconds() - busy) / (CACurrentMediaTime() - start) * 100
        changes = []
        others = []
        try pass(awake: true)
        report(name, changes)
        if !others.isEmpty { report("\(name), nothing changed", others) }
        print(String(format: "PERF %@: main thread %.0f%%", name, share))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    private func threadSeconds() -> Double {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
    }

    /// Puts the window on the display, where Core Animation treats it as it
    /// does the user's, yet barely visible and out of the pointer's way.
    private func show(_ controller: SettingsWindowController) throws -> NSView {
        let window = try XCTUnwrap(controller.window)
        window.setFrame(NSRect(x: 80, y: 80, width: 1280, height: 800), display: true)
        window.ignoresMouseEvents = true
        window.orderFront(nil)
        let content = try XCTUnwrap(window.contentView)
        settle(content)
        return content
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
        print(String(format: "PERF %@: n=%d median=%.1fms p90=%.1fms p95=%.1fms max=%.1fms", name, samples.count, median,
                     sorted[min(sorted.count - 1, sorted.count * 9 / 10)], sorted[min(sorted.count - 1, sorted.count * 95 / 100)], worst))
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
