import AppKit
import XCTest

final class BoardComparisonTests: XCTestCase {
    func testIdenticalPixelsHaveNoDifference() throws {
        let difference = try BoardPixelDifference(bitmap(), bitmap())
        XCTAssertEqual(difference.changedRatio, 0)
        XCTAssertEqual(difference.largestRegion, 0)
        XCTAssertTrue(difference.passes)
    }

    func testIdenticalPixelsAtDifferentScalesAreRejected() throws {
        let candidate = try bitmap()
        candidate.size = NSSize(width: 16, height: 16)
        XCTAssertThrowsError(try BoardPixelDifference(bitmap(), candidate))
    }

    func testSingleChangedCornerPixelStillGoesThroughTheBlur() throws {
        let candidate = try bitmap(black: CGRect(x: 31, y: 31, width: 1, height: 1))
        let difference = try BoardPixelDifference(bitmap(), candidate)
        XCTAssertEqual(difference.changedRatio, 4.0 / (32 * 32))
        XCTAssertEqual(difference.largestRegion, 0)
        XCTAssertTrue(difference.passes)
    }

    func testLargeDifferenceStillFailsBothLimits() throws {
        let difference = try BoardPixelDifference(bitmap(), bitmap(black: CGRect(x: 0, y: 0, width: 32, height: 32)))
        XCTAssertEqual(difference.changedRatio, 1)
        XCTAssertEqual(difference.largestRegion, 32)
        XCTAssertFalse(difference.passes)
    }

    private func bitmap(black: CGRect = .zero) throws -> NSBitmapImageRep {
        let context = try XCTUnwrap(CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor.white)
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        context.setFillColor(CGColor.black)
        context.fill(black)
        return NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
    }
}
