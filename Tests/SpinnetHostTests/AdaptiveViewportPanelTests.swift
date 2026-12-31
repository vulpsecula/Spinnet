import SpinnetTestSupport
import AppKit
import SpinnetCore
import SpinnetPluginTestKit
import XCTest
@testable import SpinnetHost

final class AdaptiveViewportPanelTests: XCTestCase {
    private let fixture = TestRepository.tests.appendingPathComponent("Fixtures/AdaptiveViewport.spinnetplugin")
    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }

    private func nativeViews(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(nativeViews) }

    private func assertPrimaryTextVisible(_ bitmap: NSBitmapImageRep, in view: NSView,
                                          cards: [NSRect], viewport: NSRect, file: StaticString = #filePath, line: UInt = #line) {
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        func hasInk(_ rect: NSRect) -> Bool {
            // The fixture draws light text on #223344. AppKit's bitmap starts at the top left.
            guard view.bounds.contains(rect) else { return false }
            for y in Int(rect.minY * scale)..<Int(ceil(rect.maxY * scale)) {
                for x in Int(rect.minX * scale)..<Int(ceil(rect.maxX * scale)) {
                    if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.redComponent > 0.35 { return true }
                }
            }
            return false
        }

        let rendered = nativeViews(view).compactMap { candidate -> (String, NSRect)? in
            guard let label = candidate as? HostLabel, !label.isHiddenOrHasHiddenAncestor else { return nil }
            let text = label.attributedText?.string ?? label.text
            var frame = NSRect.null
            for (index, unit) in text.utf16.enumerated() where unit != 32 {
                guard let glyph = label.rects(for: NSRange(location: index, length: 1)).first,
                      label.bounds.insetBy(dx: -1, dy: -1).contains(glyph), label.visibleRect.contains(glyph) else { return nil }
                var rect = label.convert(glyph, to: view)
                if !view.isFlipped { rect.origin.y = view.bounds.height - rect.maxY }
                guard hasInk(rect) else { return nil }
                frame = frame.union(rect)
            }
            guard !frame.isNull else { return nil }
            return (text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "%" }, frame)
        }
        for (label, value) in [("cpu", "25%"), ("memory", "8.59gb"), ("disk", "128.85gb"), ("battery", "72%")] {
            let matchingCard = cards.first { card in
                let bounds = card.insetBy(dx: -2, dy: -2)
                return rendered.contains { $0.0.contains(label) && bounds.contains($0.1) && viewport.contains($0.1) }
                    && rendered.contains { $0.0 == value && bounds.contains($0.1) && viewport.contains($0.1) }
            }
            XCTAssertNotNil(matchingCard, "Rendered \(label) label and literal \(value) must both be visible in the same card. Found \(rendered)", file: file, line: line)
        }
    }

    private func cardRectangles(_ bitmap: NSBitmapImageRep, points: NSSize) throws -> [NSRect] {
        let width = bitmap.pixelsWide / 2, height = bitmap.pixelsHigh / 2
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .none
        context.draw(try XCTUnwrap(bitmap.cgImage), in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var mask = [UInt8](repeating: 0, count: width * height)
        for index in mask.indices where zip(0..<3, [34, 51, 68]).allSatisfy({ abs(Int(pixels[index * 4 + $0]) - $1) < 13 }) {
            mask[index] = 1
        }
        var rectangles: [NSRect] = []
        for start in mask.indices where mask[start] == 1 {
            var queue = [start], cursor = 0, minX = start % width, maxX = minX, minY = start / width, maxY = minY
            mask[start] = 0
            while cursor < queue.count {
                let index = queue[cursor]; cursor += 1
                let x = index % width, y = index / width
                minX = min(minX,x); maxX = max(maxX,x); minY = min(minY,y); maxY = max(maxY,y)
                for next in [x > 0 ? index - 1 : -1, x + 1 < width ? index + 1 : -1,
                             y > 0 ? index - width : -1, y + 1 < height ? index + width : -1] where next >= 0 {
                    if mask[next] == 1 { mask[next] = 0; queue.append(next) }
                }
            }
            if maxX - minX > 30, maxY - minY > 20 {
                let scaleX = points.width / CGFloat(width), scaleY = points.height / CGFloat(height)
                rectangles.append(NSRect(x:CGFloat(minX) * scaleX,y:CGFloat(minY) * scaleY,
                    width:CGFloat(maxX - minX + 1) * scaleX,height:CGFloat(maxY - minY + 1) * scaleY))
            }
        }
        return rectangles
    }

    func testFourMetricCardsFillBothViewportDimensionsAcrossDensityChanges() throws {
        try XCTSkipIf(SlowTests.skipped, SlowTests.reason)
        _ = NSApplication.shared
        let helper = try PluginTestHelper(); defer { helper.shutdown() }
        let plugin = try PluginUnderTest(packageAt: fixture)
        let page = PluginTestPage("cards", of: plugin, helper: helper)
        try page.open()
        let json = try XCTUnwrap(page.pageJSON)
        let permits = PluginInterfaceContracts.host.permitting(try PluginManifestLoader.load(packageAt: fixture).manifest)
        var samples = 0
        let sources = HostRunSources(adapters: ["system.metrics": HostSourceAdapter(minimumInterval:1,deadline:1,authorize:{ _,_ in },sample:{ _,_,_ in
            samples += 1
            return .object(["cpu":.object(["busy":.number(0.25)]),"memory":.object(["used_bytes":.number(8_589_934_592),"total_bytes":.number(17_179_869_184)]),"disk":.object(["available_bytes":.number(128_849_018_880),"total_bytes":.number(1_099_511_627_776)]),"battery":.object(["charge":.number(0.72),"power_source":.string("Battery")])])
        })],schedule:{ _,_ in },background:{ $0() },executor:{ $0() })
        let harness = try PageHarness(sources:sources,permits: permits)
        try harness.open(json)
        let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
        let window = PluginViewPanelWindow(pageModel: model)
        window.resizing = model.page.resizing
        window.show(near: NSPoint(x: 400, y: 700)); defer { window.close() }
        settle()
        sources.setVisible(true,pluginID:PageHarness.pluginID); settle()
        let native = try XCTUnwrap(window.contentView?.window)
        native.appearance = NSAppearance(named:.darkAqua)
        for size in [NSSize(width:440,height:420), NSSize(width:440,height:700), NSSize(width:860,height:420), NSSize(width:860,height:650), NSSize(width:1200,height:800)] {
            window.simulateUserResize(to: NSRect(origin:.init(x:100,y:100),size:size)); settle()
            let view = try XCTUnwrap(native.contentView)
            let scroll = try XCTUnwrap(nativeViews(view).compactMap { $0 as? NSScrollView }.first)
            let viewport = scroll.contentView.convert(scroll.contentView.bounds,to:view)
            XCTAssertLessThanOrEqual(try XCTUnwrap(scroll.documentView).bounds.height, scroll.contentView.bounds.height + 2,
                "No scrolling at supported frame \(size)")
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in:view.bounds))
            view.cacheDisplay(in:view.bounds,to:bitmap)
            let cards = try cardRectangles(bitmap,points:view.bounds.size)
            XCTAssertEqual(cards.count,4,"All four actual styled card backgrounds exist")
            guard !cards.isEmpty else { return XCTFail("No native card background pixels") }
            let drawnViewport = view.isFlipped ? viewport : NSRect(x:viewport.minX,y:view.bounds.height - viewport.maxY,width:viewport.width,height:viewport.height)
            XCTAssertEqual(try XCTUnwrap(cards.map(\.minY).min()),drawnViewport.minY,accuracy:2)
            XCTAssertEqual(try XCTUnwrap(cards.map(\.maxY).max()),drawnViewport.maxY,accuracy:2,"Cards fill the actual remaining height")
            XCTAssertEqual(try XCTUnwrap(cards.map(\.minX).min()),drawnViewport.minX,accuracy:2)
            XCTAssertEqual(try XCTUnwrap(cards.map(\.maxX).max()),drawnViewport.maxX,accuracy:2)
            for card in cards { XCTAssertTrue(drawnViewport.insetBy(dx:-2,dy:-2).contains(card)) }
            assertPrimaryTextVisible(bitmap, in: view, cards: cards, viewport: drawnViewport)
            for metric in ["cpu","memory","disk","battery"] {
                XCTAssertNotNil(model.sourceText(metric + "-value"),"Required primary value remains source-bound")
            }
            XCTAssertEqual(samples,1,"Reflow never resamples the source")
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("viewport-\(Int(size.width))x\(Int(size.height)).png")
            try XCTUnwrap(bitmap.representation(using:.png,properties:[:])).write(to:file)
            print("Viewport \(size), actual \(viewport), cards \(cards), image \(file.path)")
        }
        XCTAssertEqual(harness.events.count, 0)
    }
    func testDensityChangesKeepNativeEditingAndSourceCadenceAndFallbackStaysReadable() throws {
        _ = NSApplication.shared
        let helper = try PluginTestHelper(); defer { helper.shutdown() }
        let plugin = try PluginUnderTest(packageAt:fixture)
        let page = PluginTestPage("cards",of:plugin,helper:helper,input:.object(["probe":.bool(true)]))
        try page.open()
        let permits = PluginInterfaceContracts.host.permitting(try PluginManifestLoader.load(packageAt:fixture).manifest)
        var samples = 0, clock: TimeInterval = 0
        var scheduled: [(at:TimeInterval,run:()->Void)] = []
        let sources = HostRunSources(adapters:["system.metrics":HostSourceAdapter(minimumInterval:1,deadline:1,authorize:{ _,_ in },sample:{ _,_,_ in
            samples += 1
            return .object(["cpu":.object(["busy":.number(samples == 1 ? 0.25 : 0.5)])])
        })],now:{ clock },schedule:{ delay,run in scheduled.append((clock + delay,run)) },background:{ $0() },executor:{ $0() })
        let harness = try PageHarness(sources:sources,permits:permits)
        try harness.open(try XCTUnwrap(page.pageJSON))
        let model = try XCTUnwrap(harness.windows.pageModel(for:PageHarness.pluginID))
        let window = PluginViewPanelWindow(pageModel:model)
        window.resizing = model.page.resizing
        window.show(near:.init(x:400,y:700)); defer { window.close() }
        settle(); sources.setVisible(true,pluginID:PageHarness.pluginID); settle()
        let field = try XCTUnwrap(model.focusTarget("note") as? NSTextField)
        let native = try XCTUnwrap(field.window)
        XCTAssertTrue(native.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.selectAll(nil); editor.insertText("retained note",replacementRange:editor.selectedRange())
        editor.setSelectedRange(.init(location:4,length:0))
        let events = harness.events.count, timers = scheduled.count
        for size in [NSSize(width:440,height:420),NSSize(width:440,height:700),NSSize(width:860,height:650),NSSize(width:860,height:420)] {
            window.simulateUserResize(to:.init(origin:.init(x:100,y:100),size:size)); settle()
            XCTAssertTrue(model.focusTarget("note") === field)
            XCTAssertTrue(field.currentEditor() === editor)
            XCTAssertEqual(editor.selectedRange(),.init(location:4,length:0))
            XCTAssertEqual(model.text(of:"note"),"retained note")
            XCTAssertEqual(model.sourceText("cpu-value")?.text,"25%")
            XCTAssertEqual(samples,1); XCTAssertEqual(scheduled.count,timers)
            XCTAssertEqual(harness.events.count,events,"No density or resize event invokes the Plugin")
        }
        clock = 1
        let due = scheduled.filter { $0.at <= clock }; scheduled.removeAll { $0.at <= clock }; due.forEach { $0.run() }; settle()
        XCTAssertEqual(samples,2)
        XCTAssertEqual(model.sourceText("cpu-value")?.text,"50%","Existing cadence updates the same identified binding")
        XCTAssertEqual(harness.events.count,events)

        var fallback = try XCTUnwrap(page.pageJSON)
        guard case .object(var root) = fallback, case .array(var content)? = root["content"], case .object(var adaptive) = content[0] else { return XCTFail("No fixture") }
        root["resizable"] = .object(["min_height":.number(120)])
        adaptive["fit"] = .object(["profiles":.array([.object(["id":.string("readable"),"min_card_width":.number(600),"min_card_height":.number(48)])])])
        content[0] = .object(adaptive); root["content"] = .array(content); fallback = .object(root)
        try harness.open(fallback)
        window.resizing = model.page.resizing
        window.simulateUserResize(to:.init(x:100,y:100,width:440,height:160)); settle()
        let view = try XCTUnwrap(native.contentView)
        let scroll = try XCTUnwrap(nativeViews(view).compactMap { $0 as? NSScrollView }.first)
        XCTAssertGreaterThan(try XCTUnwrap(scroll.documentView).bounds.height,scroll.contentView.bounds.height)
        XCTAssertEqual(model.text(of:"note"),"retained note")
    }

}
