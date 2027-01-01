import CoreVideo
import XCTest
@testable import SpinnetHost

final class CapturedWindowPictureTests: XCTestCase {
    func testOnlyAChangeInThePictureCountsAsOne() throws {
        let picture = try buffer()
        XCTAssertTrue(CapturedFrames.isSame(picture, try buffer()))
        XCTAssertFalse(CapturedFrames.isSame(picture, try buffer { $0[$1 * 29 + 32 * 4 - 1] = 9 }), "the last pixel")
        XCTAssertFalse(CapturedFrames.isSame(picture, try buffer(height: 31)))
    }

    func testBytesAfterARowAreNoChange() throws {
        let narrow = try buffer(width: 33)
        let padded = try buffer(width: 33) { bytes, stride in
            for row in 0..<30 { for byte in (33 * 4)..<stride { bytes[row * stride + byte] = 9 } }
        }
        try XCTSkipUnless(CVPixelBufferGetBytesPerRow(narrow) > 33 * 4, "This pixel buffer has no row padding to compare")
        XCTAssertTrue(CapturedFrames.isSame(narrow, padded))
    }

    func testAWindowThatStopsChangingRests() throws {
        var frames = CapturedFrames()
        XCTAssertEqual(frames.receive(try buffer(), at: 10), .new)
        XCTAssertEqual(frames.receive(try buffer(), at: 11.9), .unchanged)
        XCTAssertFalse(frames.startsResting(at: 12))
        XCTAssertTrue(frames.startsResting(at: 12.1))
        XCTAssertFalse(frames.startsResting(at: 13), "told once")
        XCTAssertEqual(frames.receive(try buffer { bytes, _ in bytes[0] = 9 }, at: 13), .new)
        XCTAssertFalse(frames.startsResting(at: 14.9))
        XCTAssertTrue(frames.startsResting(at: 15.1))
    }

    func testAFrameSeenBeforeLastIsDrawnButKeepsTheWindowResting() throws {
        var frames = CapturedFrames()
        let other = try buffer { bytes, _ in bytes[0] = 6 }
        _ = frames.receive(try buffer(), at: 10)
        XCTAssertEqual(frames.receive(other, at: 10.1), .new)
        XCTAssertTrue(frames.startsResting(at: 13))
        XCTAssertEqual(frames.receive(try buffer(), at: 13.1), .returning)
        XCTAssertEqual(frames.receive(other, at: 13.2), .returning)
        XCTAssertFalse(frames.startsResting(at: 20), "still resting")
    }

    func testAPictureThatHasJustComeUpDoesNotRest() throws {
        var frames = CapturedFrames()
        _ = frames.receive(try buffer(), at: 10)
        XCTAssertTrue(frames.startsResting(at: 13))
        frames.stayAwake(at: 20)
        XCTAssertFalse(frames.startsResting(at: 21))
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
