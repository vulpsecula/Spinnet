import AppKit
import XCTest

extension NSWindow {
    @discardableResult
    func finishTestEditing() -> Bool {
        guard let editor = firstResponder as? NSTextView, editor.isFieldEditor,
              editor.isAutomaticTextReplacementEnabled else { return makeFirstResponder(nil) }
        // Committing synthetic input can synchronously wait for AppKit's data
        // detectors. The next field in the window will reuse this editor.
        editor.isAutomaticTextReplacementEnabled = false
        defer { editor.isAutomaticTextReplacementEnabled = true }
        return makeFirstResponder(nil)
    }
}

extension XCTestCase {
    func drainMainQueue() {
        let drained = expectation(description: "Previously queued main-thread work completed")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 2)
    }

    @MainActor
    func runMainLoop(timeout: TimeInterval = 2, until condition: () -> Bool) {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while !condition(), ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }
}
