import AppKit
import SpinnetCore
import SpinnetWindowing
import UniformTypeIdentifiers
import XCTest
@testable import SpinnetHost

@MainActor
final class MenuItemIconPictureTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")
    private var pictures: MenuItemIconPictures { MenuItemIconPictures(directory: folder.appendingPathComponent("Icons")) }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("IconPictures-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        MenuItemIconPictures.current = pictures
    }

    override func tearDown() async throws {
        MenuItemIconPictures.current = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private func file(_ name: String, _ type: NSBitmapImageRep.FileType = .png, width: Int, height: Int,
                      inset: CGFloat = 0) throws -> URL {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.systemRed.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).insetBy(dx: inset, dy: inset).fill()
        NSGraphicsContext.restoreGraphicsState()
        let url = folder.appendingPathComponent(name)
        try XCTUnwrap(bitmap.representation(using: type, properties: [:])).write(to: url)
        return url
    }

    private func added(_ url: URL) throws -> NSBitmapImageRep {
        let copy = try XCTUnwrap(pictures.url(of: pictures.add(contentsOf: url)))
        return try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: copy)))
    }

    private func item(_ icon: MenuItemOwnIcon?) throws -> MenuItemConfiguration {
        try MenuItemConfiguration(primaryActionID: ActionID("run"), icon: icon)
    }

    func testALargePictureIsKeptSmallInItsProportionsAndRoundedLikeAnAppIcon() throws {
        for (name, type) in [("photo.jpg", NSBitmapImageRep.FileType.jpeg), ("photo.png", .png), ("photo.tiff", .tiff)] {
            let icon = try added(file(name, type, width: 1200, height: 600))
            XCTAssertEqual([icon.pixelsWide, icon.pixelsHigh], [256, 128], name)
            XCTAssertEqual(try XCTUnwrap(icon.colorAt(x: 0, y: 0)).alphaComponent, 0, accuracy: 0.01, name)
            XCTAssertEqual(try XCTUnwrap(icon.colorAt(x: 128, y: 64)).alphaComponent, 1, accuracy: 0.01, name)
        }
    }

    func testAPictureWithTransparentCornersKeepsItsShape() throws {
        let icon = try added(file("logo.png", width: 100, height: 100, inset: 10))
        XCTAssertEqual([icon.pixelsWide, icon.pixelsHigh], [100, 100])
        XCTAssertEqual(try XCTUnwrap(icon.colorAt(x: 2, y: 2)).alphaComponent, 0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(icon.colorAt(x: 12, y: 12)).alphaComponent, 1, accuracy: 0.01,
                       "Its own corners are not rounded")
    }

    func testAVectorPictureIsDrawnAtFullSize() throws {
        let svg = folder.appendingPathComponent("logo.svg")
        try Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><circle cx="12" cy="12" r="10"/></svg>"#.utf8)
            .write(to: svg)
        let pdf = folder.appendingPathComponent("logo.pdf")
        var box = CGRect(x: 0, y: 0, width: 24, height: 24)
        let context = try XCTUnwrap(CGContext(pdf as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.fillEllipse(in: box.insetBy(dx: 2, dy: 2))
        context.endPDFPage()
        context.closePDF()
        for url in [svg, pdf] {
            let icon = try added(url)
            XCTAssertEqual([icon.pixelsWide, icon.pixelsHigh], [256, 256], url.lastPathComponent)
            XCTAssertEqual(try XCTUnwrap(icon.colorAt(x: 0, y: 0)).alphaComponent, 0, accuracy: 0.01)
            XCTAssertEqual(try XCTUnwrap(icon.colorAt(x: 128, y: 128)).alphaComponent, 1, accuracy: 0.01)
        }
    }

    func testAFileThatIsNoPictureIsRefusedAndNothingIsKept() throws {
        let url = folder.appendingPathComponent("notes.png")
        try Data("not a picture".utf8).write(to: url)
        XCTAssertThrowsError(try pictures.add(contentsOf: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pictures.directory.path))
    }

    func testTheIconOutlivesTheChosenFileAndFallsBackToTheDefaultWithoutItsCopy() throws {
        let original = try file("logo.png", width: 64, height: 64)
        let name = try pictures.add(contentsOf: original)
        try FileManager.default.removeItem(at: original)
        let resolve = {
            MenuItemIcon.resolve(ownIcon: .picture(name), pluginIcon: .symbol("music.note"), primaryAvailability: .available)
        }
        XCTAssertEqual(resolve().picture?.url, pictures.directory.appendingPathComponent(name))
        XCTAssertNotNil(PackagePictures.image(of: try XCTUnwrap(resolve().picture), isDark: false))

        try FileManager.default.removeItem(at: pictures.directory)
        XCTAssertEqual(resolve(), MenuItemIcon(symbolName: "music.note"))
    }

    func testLaunchRemovesOnlyPicturesNoMenuItemUses() throws {
        let kept = try pictures.add(contentsOf: file("a.png", width: 64, height: 64))
        let unused = try pictures.add(contentsOf: file("b.png", width: 32, height: 32))
        let other = pictures.directory.appendingPathComponent("mine.png")
        try Data("x".utf8).write(to: other)
        pictures.removeAll(except: [kept])
        XCTAssertNotNil(pictures.url(of: kept))
        XCTAssertNil(pictures.url(of: unused))
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path))
    }

    func testAPictureIsSavedApartFromSymbolsAndOnlyUnderANameOfItsOwn() throws {
        let name = String(repeating: "0a", count: 32) + ".png"
        let saved = try JSONEncoder().encode(item(.picture(name)))
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        XCTAssertEqual(fields["icon_picture"] as? String, name)
        XCTAssertNil(fields["icon"], "A Host without pictures shows the default icon")
        XCTAssertEqual(try JSONDecoder().decode(MenuItemConfiguration.self, from: saved).icon, .picture(name))
        XCTAssertEqual(try item(.picture(name)).withAlias("Mine").icon, .picture(name))
        for bad in ["../configuration.json", "/etc/hosts", "logo.png", "../" + name, name.uppercased(), ""] {
            XCTAssertNil(try item(.picture(bad)).icon, bad)
        }
    }

    func testChoosingAnImageInThePickerSetsTheIconAndCancellingKeepsIt() throws {
        var chosen: [MenuItemOwnIcon?] = []
        let picker = MenuItemIconPickerView(icon: "star", defaultIcon: MenuItemIcon(symbolName: "globe")) { icon, _ in chosen.append(icon) }
        picker.askForPicture = { nil }
        try chooseImage(in: picker)
        XCTAssertTrue(chosen.isEmpty)

        let url = try file("logo.png", width: 64, height: 64)
        picker.askForPicture = { url }
        try chooseImage(in: picker)
        let name = try XCTUnwrap(chosen.first??.pictureName)
        XCTAssertEqual(chosen.count, 1)
        XCTAssertNotNil(pictures.url(of: name))
    }

    func testAnUnreadableImageReopensThePickerWithTheReasonAndKeepsTheIcon() throws {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled],
                                backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let picker = MenuItemIconPickerView(icon: "star", defaultIcon: MenuItemIcon(symbolName: "globe")) { _, _ in
            XCTFail("The icon must not change")
        }
        window.contentView?.addSubview(picker)
        picker.frame = NSRect(origin: NSPoint(x: 40, y: 80), size: picker.intrinsicContentSize)
        window.orderFront(nil)
        let bad = folder.appendingPathComponent("bad.png")
        try Data("not a picture".utf8).write(to: bad)
        picker.askForPicture = { bad }
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        try chooseImage(in: picker)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertNil(window.attachedSheet)
        let popover = try XCTUnwrap(NSApp.windows.first { !before.contains(ObjectIdentifier($0)) && $0.isVisible })
        func labels(_ view: NSView) -> [HostLabel] { (view as? HostLabel).map { [$0] } ?? view.subviews.flatMap(labels) }
        let reason = try XCTUnwrap(labels(try XCTUnwrap(popover.contentView))
            .first { $0.text == localized("This image could not be read. Choose another.") })
        XCTAssertGreaterThan(reason.frame.width, 0)
        XCTAssertLessThanOrEqual(reason.size(forWidth: .infinity).width, reason.frame.width)
    }

    private func imagesPage(of picker: MenuItemIconPickerView) -> NSView {
        let panel = picker.makePanel()
        panel.show(page: .images)
        return panel
    }

    private func chooseImage(in picker: MenuItemIconPickerView) throws {
        func buttons(_ view: NSView) -> [NSButton] { (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons) }
        try XCTUnwrap(buttons(imagesPage(of: picker)).first { $0.accessibilityLabel() == localized("Choose Image") }).performClick(nil)
    }
}
