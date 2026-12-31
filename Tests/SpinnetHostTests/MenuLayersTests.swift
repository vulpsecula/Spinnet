import AppKit
import Metal
import QuartzCore
import SpinnetCore
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

final class MenuLayersTests: XCTestCase {
    private static let device = MTLCreateSystemDefaultDevice()
    private var window: NSWindow?

    private var launchArguments: [String: Any] = [:]

    override func setUpWithError() throws {
        launchArguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        _ = NSApplication.shared
        try XCTSkipIf(Self.device == nil, "Compositing off screen needs Metal")
        reduceMotion(false)
    }

    /// Spinnet's own Reduce Motion, for this process alone: what is saved is
    /// shared by every test run, and may be left over from one cut short.
    private func reduceMotion(_ reduced: Bool) {
        let arguments = launchArguments.merging([HostStyle.reduceMotionDefaultsKey: reduced]) { $1 }
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }

    override func tearDown() {
        // Put back, not removed: removeVolatileDomain leaves this domain as it
        // is, and the value would hide what later tests in the process save.
        UserDefaults.standard.setVolatileDomain(launchArguments, forName: UserDefaults.argumentDomain)
        XCTAssertEqual(UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain) as NSDictionary,
                       launchArguments as NSDictionary, "Reduce Motion stays overridden for the tests that follow")
        window?.close()
        window = nil
        HostStyle.displayOptions = nil
    }

    private func background(_ look: MenuPictures.Look) -> NSColor {
        look.theme == "Dark" ? .init(srgbRed: 0.2, green: 0.25, blue: 0.4, alpha: 1) : .init(srgbRed: 0.7, green: 0.8, blue: 0.95, alpha: 1)
    }

    private func composited(_ layer: CALayer, size: CGSize, on background: NSColor, at time: TimeInterval) throws -> CGContext {
        let device = try XCTUnwrap(Self.device), result = MenuPictures.context(size)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: result.width, height: result.height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let renderer = CARenderer(mtlTexture: texture, options: [
            kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, kCARendererMetalCommandQueue: queue
        ])
        let stage = CALayer(), animations = Self.animations(in: layer)
        withoutLayerActions {
            stage.frame = CGRect(x: 0, y: 0, width: result.width, height: result.height)
            stage.backgroundColor = background.usingColorSpace(.sRGB)?.cgColor
            stage.anchorPoint = .zero
            stage.position = .zero
            stage.sublayerTransform = CATransform3DMakeScale(MenuPictures.scale, MenuPictures.scale, 1)
            stage.addSublayer(layer)
            renderer.layer = stage
            renderer.bounds = stage.bounds
        }
        CATransaction.flush()
        // A layer loses its animations with its place in a tree.
        withoutLayerActions { animations.forEach { $0.layer.add($0.animation, forKey: $0.key) } }
        CATransaction.flush()
        renderer.beginFrame(atTime: time, timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        let fence = try XCTUnwrap(queue.makeCommandBuffer())
        fence.commit()
        fence.waitUntilCompleted()
        // A texture's rows run up from the bottom here, a bitmap's down.
        for row in 0..<result.height {
            texture.getBytes(result.data! + (result.height - 1 - row) * result.bytesPerRow, bytesPerRow: result.bytesPerRow,
                             from: MTLRegionMake2D(0, row, result.width, 1), mipmapLevel: 0)
        }
        withoutLayerActions {
            layer.removeFromSuperlayer()
            renderer.layer = nil
        }
        return result
    }

    private static func animations(in layer: CALayer) -> [(layer: CALayer, key: String, animation: CAAnimation)] {
        let own = (layer.animationKeys() ?? []).compactMap { key -> (CALayer, String, CAAnimation)? in
            // It would go once its time is up, however long the test takes.
            guard let animation = layer.animation(forKey: key)?.copy() as? CAAnimation else { return nil }
            animation.isRemovedOnCompletion = false
            return (layer, key, animation)
        }
        let below = (layer.sublayers ?? []) + [layer.mask].compactMap { $0 }
        return own + below.flatMap { animations(in: $0) }
    }

    private func shown(_ view: RadialMenuView, look: MenuPictures.Look, at time: TimeInterval = CACurrentMediaTime()) throws -> CGContext {
        CATransaction.flush()
        let root = view.layers.root, parent = root.superlayer
        let animations = Self.animations(in: root)
        defer {
            withoutLayerActions {
                parent?.addSublayer(root)
                animations.forEach { $0.layer.add($0.animation, forKey: $0.key) }
            }
        }
        return try composited(root, size: view.bounds.size, on: background(look), at: time)
    }

    private func check(_ view: RadialMenuView, _ look: MenuPictures.Look, _ state: String, largest: Int, pixels: Int, mean: Double = 0.25,
                       at time: TimeInterval? = nil, file: StaticString = #filePath, line: UInt = #line) throws {
        let shown = try shown(view, look: look, at: time ?? CACurrentMediaTime())
        let drawn = view.at(time ?? .infinity) { MenuPictures.drawn(view, on: background(look)) }
        let difference = MenuPictures.difference(shown, drawn)
        if let folder = ProcessInfo.processInfo.environment["MENU_PICTURES"] {
            print("SHOWN \(look) \(state): \(difference)")
            let file = URL(fileURLWithPath: folder).appendingPathComponent("\(look) \(state)")
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            if difference.largest > largest || difference.pixels > pixels || ProcessInfo.processInfo.environment["MENU_PICTURES_ALL"] != nil {
                try MenuPictures.write(shown, to: file.appendingPathExtension("shown.png"))
                try MenuPictures.write(drawn, to: file.appendingPathExtension("drawn.png"))
            }
        }
        XCTAssertLessThanOrEqual(difference.largest, largest, "\(look) \(state): \(difference)", file: file, line: line)
        XCTAssertLessThanOrEqual(difference.pixels, pixels, "\(look) \(state): \(difference)", file: file, line: line)
        XCTAssertLessThanOrEqual(difference.mean, mean, "\(look) \(state): \(difference)", file: file, line: line)
    }

    // Flushing can redraw a view that still needs display, replacing its
    // keyframes. Both rendering paths must sample the committed timeline.
    private static func motionStart(in root: CALayer) -> TimeInterval {
        CATransaction.flush()
        return animations(in: root).compactMap { layer, _, animation -> TimeInterval? in
            guard animation is CAKeyframeAnimation else { return nil }
            return layer.convertTime(animation.beginTime, to: nil)
        }.max() ?? CACurrentMediaTime()
    }

    func testMotionStartsAtTheCommittedKeyframeEvenWhenSamplingRunsLate() {
        let root = CALayer(), layer = CALayer()
        layer.speed = 0.5
        root.addSublayer(layer)
        let start = CACurrentMediaTime() - 0.04
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [0, 1]
        animation.beginTime = layer.convertTime(start, from: nil)
        animation.duration = 1
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: "fade")
        XCTAssertEqual(Self.motionStart(in: root), start, accuracy: 0.000_001)
    }

    private func checkMotion(_ view: RadialMenuView, _ look: MenuPictures.Look, _ state: String,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        view.updateLayer()
        let start = Self.motionStart(in: view.layers.root)
        for elapsed in [0.0, 0.04, 0.09, 0.15] {
            try check(view, look, "\(state) \(elapsed)", largest: 255, pixels: elapsed == 0 ? 30_000 : 24_000,
                      mean: elapsed == 0 ? 0.7 : 0.6, at: start + elapsed, file: file, line: line)
        }
    }

    private func select(_ index: Int?, in view: RadialMenuView) {
        guard let index else { return }
        if view.presentationMode == .editor { return view.selectEditorItem(at: index) }
        view.updateRuntimeSelection(at: view.geometryLayout.itemCenter(
            index: index, center: CGPoint(x: view.bounds.midX, y: view.bounds.midY)))
    }

    private let edges = (largest: 90, pixels: 1200)

    private func compare(_ looks: [MenuPictures.Look]) throws {
        for look in looks {
            for selected in [nil, 0, 1, 5] as [Int?] where selected ?? 0 < look.count {
                let view = try MenuPictures.view(look)
                view.wantsLayer = true
                select(selected, in: view)
                view.updateLayer()
                if let selected {
                    try check(view, look, "raised \(selected)", largest: edges.largest,
                              pixels: edges.pixels * (look.count == 1 ? 2 : 1))
                } else {
                    try check(view, look, "at rest", largest: 8, pixels: 0)
                }
            }
        }
    }

    func testTheLayersShowWhatTheEditorModeMenuDraws() throws {
        try compare(MenuPictures.looks.filter { $0.mode == .editor && $0.count == 8 && !$0.app && $0.names == "Icon and Name" })
    }

    func testTheLayersShowWhatTheMenuDrawsForAnAppAndWithoutNames() throws {
        try compare(MenuPictures.looks.filter { $0.app || $0.names != "Icon and Name" })
    }

    func testTheLayersShowWhatTheMenuDrawsForAnyNumberOfSlots() throws {
        try compare(MenuPictures.looks.filter { $0.count != 8 })
    }

    func testTheLayersShowWhatTheRuntimeModeMenuDraws() throws {
        try compare(MenuPictures.looks.filter { $0.mode == .runtime })
    }

    /// `view` in a window that is on screen but shows nothing and never
    /// takes the pointer, so that its keys rise instead of jumping.
    private func display(_ view: RadialMenuView) {
        let window = HostWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.contentView?.wantsLayer = true
        window.contentView?.addSubview(view)
        window.orderBack(nil)
        self.window = window
        view.updateLayer()
    }

    private func settle(_ view: RadialMenuView) {
        let deadline = Date().addingTimeInterval(3)
        repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) } while !view.layers.isReady && Date() < deadline
        view.updateLayer()
    }

    func testARiseLooksLikeTheMenuDrawnAtEachMoment() throws {
        for look in [MenuPictures.Look(), .init(theme: "Dark"), .init(theme: "Dark", liquid: false), .init(count: 3)] {
            let view = try MenuPictures.view(look)
            display(view)
            settle(view)
            let drawn = view.layers.drawnPictures
            view.selectEditorItem(at: 1)
            try checkMotion(view, look, "rising")
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            view.selectEditorItem(at: 0)
            try checkMotion(view, look, "changing over")
            XCTAssertLessThanOrEqual(view.layers.drawnPictures - drawn, 2, "Only the two hints are drawn")
        }
    }

    func testKeysKeepTheirCornersInEveryFrame() throws {
        for (look, reduced) in [(MenuPictures.Look(mode: .runtime), false), (.init(count: 5), false), (.init(count: 12), true)] {
            reduceMotion(reduced)
            let view = try MenuPictures.view(look)
            display(view)
            settle(view)
            for (from, to) in [(0, 1), (3, 2)] {
                select(from, in: view)
                view.updateLayer()
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                select(to, in: view)
                view.updateLayer()
                let start = CACurrentMediaTime(), cut = view.glassCut
                let animations = Self.animations(in: cut), size = view.bounds.size
                for frame in 0..<36 {
                    let time = start + Double(frame) / 72
                    let shown = try composited(cut, size: size, on: .white, at: time)
                    withoutLayerActions { animations.forEach { $0.layer.add($0.animation, forKey: $0.key) } }
                    let whole = MenuPictures.context(size)
                    whole.setFillColor(.white)
                    whole.fill(CGRect(x: 0, y: 0, width: whole.width, height: whole.height))
                    whole.scaleBy(x: MenuPictures.scale, y: MenuPictures.scale)
                    whole.setFillColor(.black)
                    view.at(time) {
                        whole.addPath(view.discPath)
                        whole.fillPath()
                        for index in view.slots.indices where view.raiseValue(at: index) > 0 {
                            whole.addPath(view.keyPath(at: index))
                            whole.fillPath()
                        }
                    }
                    let difference = MenuPictures.difference(shown, whole)
                    XCTAssertLessThanOrEqual(difference.largest, edges.largest, "\(look) \(from) to \(to), frame \(frame): \(difference)")
                }
            }
        }
    }

    @MainActor
    func testAKeyRisingUnderThePointerIsNotTinted() throws {
        let view = try MenuPictures.view(.init())
        display(view)
        settle(view)
        let point = view.geometryLayout.itemCenter(index: 2, center: CGPoint(x: view.bounds.midX, y: view.bounds.midY))
        waitForMouseRelease()
        view.mouseMoved(with: try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)))
        XCTAssertEqual(view.hoveredIndex, 2)
        XCTAssertEqual(view.raiseTarget(at: 2), 1)
        let start = CACurrentMediaTime()
        for elapsed in stride(from: 0, through: 0.4, by: 0.01) {
            view.at(start + elapsed) { XCTAssertFalse(view.showsHoverTint(at: 2), "\(elapsed) s after the pointer came") }
        }
    }

    func testTheFirstSelectedKeyRises() throws {
        let view = try MenuPictures.view(.init(mode: .runtime))
        display(view)
        select(1, in: view)
        XCTAssertLessThan(view.raiseValue(at: 1), 0.5)
        XCTAssertTrue(view.isSlotMoving(at: 1, after: CACurrentMediaTime()))
    }

    func testTheMenuInSettingsCastsTheShadowsOfTheMenuInUse() throws {
        func shadow(_ mode: RadialMenuPresentationMode) throws -> [Int] {
            let view = try MenuPictures.view(.init(count: 8, mode: mode))
            let picture = MenuPictures.drawn(view, on: .white), s = MenuPictures.scale
            let pixels = picture.data!.bindMemory(to: UInt8.self, capacity: picture.bytesPerRow * picture.height)
            let unit = RadialMenuView.unit(view.geometryLayout)
            return [2, 6, 10, 14, 18, 22, 26].map { distance in
                let y = view.discRect.minY - CGFloat(distance) * unit, x = view.bounds.midX
                return Int(pixels[(picture.height - 1 - Int(y * s)) * picture.bytesPerRow + Int(x * s) * 4])
            }
        }
        let settings = try shadow(.editor), inUse = try shadow(.runtime)
        XCTAssertLessThan(inUse[3], 250, "There is a shadow to compare")
        for (a, b) in zip(settings, inUse) { XCTAssertLessThanOrEqual(abs(a - b), 3, "\(settings) in Settings, \(inUse) in use") }
    }

    private func editorSlots(_ count: Int) throws -> [EditorMenuSlot] {
        try (0..<count).map { EditorMenuSlot(id: UUID(), presentation: try MenuPictures.slot($0, app: false)) }
    }

    func testSlotsMakingRoomLookLikeTheMenuDrawnAtEachMoment() throws {
        for look in [MenuPictures.Look(), .init(theme: "Dark")] {
            let view = try MenuPictures.view(look), slots = try editorSlots(8)
            view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration(theme: look.theme))
            display(view)
            settle(view)
            view.previewSlotMove(id: slots[6].id, to: 1)
            try checkMotion(view, look, "making room")
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            view.updateLayer()
            try check(view, look, "gap", largest: edges.largest, pixels: edges.pixels)
        }
    }

    func testASlotOpeningForAPresetLooksLikeTheMenuDrawnAtEachMoment() throws {
        for look in [MenuPictures.Look(), .init(theme: "Dark", liquid: false)] {
            let view = try MenuPictures.view(look)
            view.updateEditorSlots(try editorSlots(6), appearance: MenuAppearanceConfiguration(theme: look.theme))
            view.presetPreview = { _ in (title: "Preset", icon: MenuItemIcon(symbolName: "star")) }
            display(view)
            settle(view)
            let pasteboard = NSPasteboard(name: .init(UUID().uuidString))
            defer { pasteboard.releaseGlobally() }
            pasteboard.setString("com.example.preset", forType: RadialMenuView.libraryPresetPasteboardType)
            let radius = view.geometryLayout.itemCenterRadius, angle = CGFloat.pi / 6 - 0.05
            let point = NSPoint(x: view.bounds.midX + sin(angle) * radius, y: view.bounds.midY + cos(angle) * radius)
            let sender = SlotDraggingInfo(source: view, pasteboard: pasteboard, location: view.convert(point, to: nil))
            XCTAssertEqual(view.draggingEntered(sender), .copy)
            XCTAssertEqual(view.presetIncomingIndex, 1)
            try checkMotion(view, look, "opening")
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            view.updateLayer()
            try check(view, look, "opened", largest: edges.largest, pixels: edges.pixels)
            sender.draggingLocation = NSPoint(x: -500, y: -500)
            view.draggingExited(sender)
            try checkMotion(view, look, "closing")
        }
    }

    func testASlotCarriedOffTheMenuAndBackDrawsNothingAgain() throws {
        let look = MenuPictures.Look(), view = try MenuPictures.view(look), slots = try editorSlots(8)
        view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration())
        display(view)
        settle(view)
        view.previewSlotMove(id: slots[4].id, to: 4)
        settle(view)
        let window = try XCTUnwrap(view.window)
        func carry(_ distance: CGFloat) {
            view.slotDragMoved(toScreen: window.convertPoint(toScreen: view.convert(
                NSPoint(x: view.bounds.midX, y: view.bounds.midY - view.geometryLayout.outerRadius * distance), to: nil)))
            view.updateLayer()
        }
        func rest() { settle(view); RunLoop.main.run(until: Date().addingTimeInterval(0.3)); settle(view) }

        func buttons() -> Set<ObjectIdentifier> { Set(view.subviews.filter { $0 is NSButton }.map(ObjectIdentifier.init)) }
        let edits = buttons()
        XCTAssertEqual(edits.count, 8)
        var drawn = view.layers.drawnPictures
        carry(1.4)
        XCTAssertTrue(view.dragRemovalArmed)
        XCTAssertLessThanOrEqual(view.layers.drawnPictures - drawn, 7 * 2, "No more than each Slot's icon and name")
        rest()
        XCTAssertLessThanOrEqual(view.layers.drawnPictures - drawn, 7 * 3, "And its key, but nothing a hover would need")
        try check(view, look, "off the Menu", largest: edges.largest, pixels: edges.pixels)

        drawn = view.layers.drawnPictures
        for _ in 0..<3 {
            carry(0.7)
            XCTAssertFalse(view.dragRemovalArmed)
            carry(1.4)
        }
        carry(0.7)
        rest()
        XCTAssertEqual(view.layers.drawnPictures, drawn, "Every picture was there already")
        XCTAssertEqual(buttons(), edits, "And so was every Edit button")
        try check(view, look, "back on the Menu", largest: edges.largest, pixels: edges.pixels)

        carry(1.4)
        view.updateEditorSlots(slots.filter { $0.id != slots[4].id }, appearance: MenuAppearanceConfiguration())
        XCTAssertEqual(buttons().count, 7)
    }

    func testSlotsTakingTheDraggedOnesPlaceStayAtRest() throws {
        let look = MenuPictures.Look(), view = try MenuPictures.view(look), slots = try editorSlots(8)
        view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration())
        display(view)
        settle(view)
        for index in [6, 5, 2] {
            view.selectEditorItem(at: index)
            settle(view)
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        }
        XCTAssertEqual(view.raiseValue(at: 2), 1, accuracy: 0.01)
        func othersRest(_ state: String) {
            for index in view.editorSlots.indices where view.editorSlots[index].id != slots[2].id {
                XCTAssertEqual(view.raiseValue(at: index), 0, accuracy: 0.001, "\(state): Slot \(index)")
            }
        }
        for target in [3, 4] {
            view.previewSlotMove(id: slots[2].id, to: target)
            view.updateLayer()
            othersRest("moved to \(target)")
        }
        let window = try XCTUnwrap(view.window), drawn = view.layers.drawnPictures
        view.slotDragMoved(toScreen: window.convertPoint(toScreen: view.convert(NSPoint(x: view.bounds.midX, y: -40), to: nil)))
        view.updateLayer()
        XCTAssertTrue(view.dragRemovalArmed)
        othersRest("off the Menu")
        XCTAssertLessThanOrEqual(view.layers.drawnPictures - drawn, 7 * 2, "No more than each Slot's icon and name")
        view.cancelSlotMovePreview()
        view.updateLayer()
        othersRest("back in place")
    }

    @MainActor
    func testAPresetCarriedOverTheMenuAgainDrawsOnlyWhatShowsIt() throws {
        let look = MenuPictures.Look(), view = try MenuPictures.view(look)
        view.updateEditorSlots(try editorSlots(6), appearance: MenuAppearanceConfiguration())
        view.presetPreview = { _ in (title: "Preset", icon: MenuItemIcon(symbolName: "star")) }
        display(view)
        settle(view)
        let pasteboard = NSPasteboard(name: .init("menu-layers-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("com.example.preset", forType: RadialMenuView.libraryPresetPasteboardType)
        let radius = view.geometryLayout.itemCenterRadius, angle = CGFloat.pi / 6 - 0.05
        let over = view.convert(NSPoint(x: view.bounds.midX + sin(angle) * radius, y: view.bounds.midY + cos(angle) * radius), to: nil)
        let sender = SlotDraggingInfo(source: view, pasteboard: pasteboard, location: over)
        MenuDragGhost.begin(in: try XCTUnwrap(view.window), icon: nil, title: "Preset", at: .zero)
        defer { MenuDragGhost.current?.land(atScreen: nil) }
        func pass() {
            sender.draggingLocation = over
            _ = view.draggingEntered(sender)
            XCTAssertEqual(view.presetIncomingIndex, 1)
            view.updateLayer()
            settle(view)
            sender.draggingLocation = NSPoint(x: -500, y: -500)
            view.draggingExited(sender)
            XCTAssertNil(view.presetIncomingIndex)
            view.updateLayer()
            settle(view)
        }
        pass()
        let drawn = view.layers.drawnPictures
        pass()
        XCTAssertEqual(view.layers.drawnPictures, drawn, "Every picture was there already")
    }

    func testAnUnscaledMenuMovesWithTheCanvasWithoutRedrawingItsPictures() throws {
        for look in [MenuPictures.Look(), .init(theme: "Dark", app: true)] {
            let view = try MenuPictures.view(look)
            view.wantsLayer = true
            func resize(to side: CGFloat) {
                view.frame.size = NSSize(width: side, height: side)
                view.updateLayer()
            }
            resize(to: 640)
            let drawn = view.layers.drawnPictures
            resize(to: 628)
            XCTAssertEqual(view.layers.drawnPictures, drawn)
            try check(view, look, "recentered", largest: 8, pixels: 0)

            resize(to: 360)
            let clipped = view.layers.drawnPictures
            resize(to: 640)
            XCTAssertGreaterThan(view.layers.drawnPictures, clipped)
            try check(view, look, "unclipped", largest: 8, pixels: 0)

            view.layers.pixelsPerPoint = 1
            view.updateLayer()
            let atOnePixelPerPoint = view.layers.drawnPictures
            resize(to: 639)
            XCTAssertGreaterThan(view.layers.drawnPictures, atOnePixelPerPoint)
        }
    }

    func testResizingTheEditorReusesPicturesUntilTheyAreDrawnAtTheNewSize() throws {
        for look in [MenuPictures.Look(), .init(theme: "Dark")] {
            let view = try MenuPictures.view(look)
            func resize(to side: CGFloat) {
                view.previewRoom = RadialMenuView.roomForHint(in: side)
                view.frame.size = NSSize(width: side, height: side)
                view.updateLayer()
            }
            display(view)
            resize(to: 610)
            settle(view)
            let radius = view.geometryLayout.outerRadius
            let drawn = view.layers.drawnPictures
            for side: CGFloat in [586, 574, 562, 550] {
                resize(to: side)
                XCTAssertEqual(view.layers.drawnPictures, drawn)
            }
            XCTAssertLessThan(view.geometryLayout.outerRadius, radius)
            settle(view)
            XCTAssertGreaterThan(view.layers.drawnPictures, drawn)
            try check(view, look, "resized", largest: 32, pixels: 600, mean: 0.4)
        }
    }

    func testHubSizeRedrawsTheCapEvenWhenTheMenusOuterRadiusIsUnchanged() throws {
        let look = MenuPictures.Look()
        let view = try MenuPictures.view(look)
        view.updateEditorSlots(try editorSlots(8), appearance: MenuAppearanceConfiguration(theme: look.theme))
        display(view)
        settle(view)
        let radius = view.geometryLayout.outerRadius
        for size in [60.0, 140, 100] {
            view.showMenuSize(of: MenuAppearanceConfiguration(theme: look.theme, hubSize: size))
            view.updateLayer()
            settle(view)
            XCTAssertEqual(view.geometryLayout.outerRadius, radius)
            try check(view, look, "Hub at \(size)", largest: 32, pixels: 600, mean: 0.4)
        }
    }

    func testADragOnMenuSizeEndsWithTheMenuDrawnAtThatSize() throws {
        for look in [MenuPictures.Look(), .init(theme: "Dark")] {
            let view = try MenuPictures.view(look), slots = try editorSlots(8)
            view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration(theme: look.theme))
            display(view)
            settle(view)
            for size in stride(from: 100, through: 136, by: 6) {
                let drawn = view.layers.drawnPictures
                view.showMenuSize(of: MenuAppearanceConfiguration(theme: look.theme, menuSize: "\(size)"))
                view.updateLayer()
                XCTAssertEqual(view.layers.drawnPictures, drawn, "A step itself draws nothing")
                try check(view, look, "on the way to \(size)", largest: 255, pixels: 60_000, mean: 1.5)
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            settle(view)
            // In a window the pictures are in the display's colours, which
            // rounds the Hub's gradient differently.
            try check(view, look, "let go", largest: 32, pixels: 600, mean: 0.4)
        }
    }

    func testTheAlternateRingLooksLikeTheMenuDrawn() throws {
        for look in MenuPictures.looks where look.mode == .runtime {
            let view = try MenuPictures.view(look)
            view.wantsLayer = true
            view.alternateActionMode = .alternateRing
            select(1, in: view)
            let ring = try XCTUnwrap(view.geometryLayout.alternateRing(itemIndex: 1, actionCount: 1))
            view.updateRuntimeSelection(at: ring.actionCenter(index: 0, center: CGPoint(x: view.bounds.midX, y: view.bounds.midY)))
            XCTAssertEqual(view.alternateRingItemIndex, 1)
            view.updateLayer()
            try check(view, look, "Alternate Ring", largest: edges.largest, pixels: edges.pixels)
        }
    }

    func testWhatEachChangeCosts() throws {
        guard ProcessInfo.processInfo.environment["SPINNET_PERF_PROBE"] == "1" else { throw XCTSkip("Set SPINNET_PERF_PROBE=1") }
        for look in [MenuPictures.Look(), .init(theme: "Dark", mode: .runtime)] {
            let view = try MenuPictures.view(look), slots = try editorSlots(8)
            if look.mode == .editor { view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration()) }
            func report(_ name: String, _ body: () -> Void) {
                let drawn = view.layers.drawnPictures, start = CACurrentMediaTime()
                body()
                CATransaction.flush()
                let cost = (CACurrentMediaTime() - start) * 1000
                print("COST \(look) \(name): " + String(format: "%.2f ms", cost) + ", \(view.layers.drawnPictures - drawn) pictures")
                // Awake, as a test left idle is run on the slow cores.
                let until = CACurrentMediaTime() + 0.1
                while CACurrentMediaTime() < until { RunLoop.main.run(mode: .default, before: .distantPast) }
            }
            report("first display") { display(view) }
            settle(view)
            report("nothing changed") { view.needsDisplay = true }
            for index in [0, 1, 2, 4, 6] { report("raise \(index)") { select(index, in: view) } }
            guard look.mode == .editor else { continue }
            for target in [1, 2, 4] { report("move to \(target)") { view.previewSlotMove(id: slots[0].id, to: target) } }
            report("names off") { view.applyAppearance(MenuAppearanceConfiguration(menuItemNames: "Icon Only")) }
        }
    }
}
