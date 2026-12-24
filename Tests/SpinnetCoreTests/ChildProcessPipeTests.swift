import Foundation
import XCTest
@testable import SpinnetCore

/// A child can exit between any two writes. Without the pipe's own setting
/// SIGPIPE would end the Host, and this test run with it.
final class ChildProcessPipeTests: XCTestCase {
    func testWritingToAnExitedChildThrows() throws {
        let pipe = Pipe().throwingOnBrokenPipe()
        try pipe.fileHandleForReading.close()
        XCTAssertThrowsError(try pipe.fileHandleForWriting.write(contentsOf: Data("late".utf8)))
    }
}
