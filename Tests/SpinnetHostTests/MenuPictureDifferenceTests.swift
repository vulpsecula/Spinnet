import AppKit
import XCTest

final class MenuPictureDifferenceTests: XCTestCase {
    func testCountsWholePixelsAcrossBlocksAndIncludesTheLastPartialBlock() throws {
        let size = CGSize(width: 33, height: 2)
        let a = MenuPictures.context(size)
        let b = MenuPictures.context(size)
        let count = a.bytesPerRow * a.height
        let p = try XCTUnwrap(a.data).assumingMemoryBound(to: UInt8.self)
        let q = try XCTUnwrap(b.data).assumingMemoryBound(to: UInt8.self)
        memset(p, 0, count)
        memset(q, 0, count)
        XCTAssertEqual(MenuPictures.difference(a, b).mean, 0)

        p[0] = 8
        q[127] = 9
        p[128] = 12
        p[129] = 9
        q[count - 1] = 12
        let result = MenuPictures.difference(a, b)
        XCTAssertEqual(result.pixels, 3, "Count a pixel once, and only above 8")
        XCTAssertEqual(result.largest, 12)
        XCTAssertEqual(result.place.x, 32, "The first maximum wins ties")
        XCTAssertEqual(result.place.y, 0)
        XCTAssertEqual(result.mean, 50 / Double(count), "All channels contribute to the mean")
    }
}
