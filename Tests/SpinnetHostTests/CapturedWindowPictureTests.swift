import CoreVideo
import XCTest
@testable import SpinnetHost

final class CapturedWindowPictureTests: XCTestCase {
    func testOnlyAChangeInThePictureCountsAsOne() throws {
        let picture = try buffer()
        XCTAssertTrue(CapturedWindowPicture.isSame(picture, try buffer()))
        XCTAssertFalse(CapturedWindowPicture.isSame(picture, try buffer { $0[$1 * 29 + 32 * 4 - 1] = 9 }), "the last pixel")
        XCTAssertFalse(CapturedWindowPicture.isSame(picture, try buffer(height: 31)))
    }

    func testBytesAfterARowAreNoChange() throws {
        let narrow = try buffer(width: 33)
        let padded = try buffer(width: 33) { bytes, stride in
            for row in 0..<30 { for byte in (33 * 4)..<stride { bytes[row * stride + byte] = 9 } }
        }
        try XCTSkipUnless(CVPixelBufferGetBytesPerRow(narrow) > 33 * 4)
        XCTAssertTrue(CapturedWindowPicture.isSame(narrow, padded))
    }

    private func buffer(width: Int = 32, height: Int = 30, change: (UnsafeMutablePointer<UInt8>, Int) -> Void = { _, _ in }) throws -> CVPixelBuffer {
        var created: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferBytesPerRowAlignmentKey: 64] as CFDictionary, &created)
        let buffer = try XCTUnwrap(created)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        bytes.update(repeating: 5, count: stride * height)
        change(bytes, stride)
        return buffer
    }
}
