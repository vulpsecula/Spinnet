import AppKit
import SwiftUI
import XCTest
@testable import SpinnetHost

@MainActor
final class ActivationReminderTwinTests: XCTestCase {
    private let purchaseURL = URL(string: "https://example.com/buy")!

    func testWithPurchaseURL() throws { try compare("activation-reminder-buy", url: purchaseURL) }

    func testWithoutPurchaseURL() throws { try compare("activation-reminder-no-buy", url: nil) }

    private func compare(_ name: String, url: URL?) throws {
        try twin(name, appKit: {
            ActivationReminderContent(purchaseURL: url, buy: { _ in }, enterCode: {}, later: {})
        }, swiftUI: {
            ActivationReminderView(purchaseURL: url, buy: { _ in }, enterCode: {}, later: {})
        })
    }

    func testButtonsInvokeTheirActionsAndClose() throws {
        for title in ["Later", "Enter Activation Code…", "Buy Spinnet…"] {
            var actions: [String] = []
            let controller = makeController(enterCode: { actions.append("code") }, buy: {
                XCTAssertEqual($0, self.purchaseURL)
                actions.append("buy")
            })
            let window = try XCTUnwrap(controller.window)
            let closed = expectation(forNotification: NSWindow.willCloseNotification, object: window)
            controller.showWindow(nil)
            let button = try XCTUnwrap(window.contentView?.subviews.compactMap { $0 as? NSButton }
                .first { $0.title == title })
            button.performClick(nil)
            wait(for: [closed], timeout: 1)
            XCTAssertFalse(window.isVisible)
            let expected = title == "Later" ? [] : title == "Enter Activation Code…" ? ["code"] : ["buy"]
            XCTAssertEqual(actions, expected)
        }
    }

    func testBuyIsTheDefaultButtonAndLaterCancels() throws {
        // The reminder's own factory, not the Settings window's.
        let controller = makeController(enterCode: {})
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        func buttons(in view: NSView) -> [NSButton] {
            view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons(in: $0) }
        }
        let buttons = buttons(in: try XCTUnwrap(window.contentView))
        XCTAssertEqual(buttons.map(\.title), [localized("Later"), localized("Enter Activation Code…"), localized("Buy Spinnet…")])
        // AppKit draws the default button in the accent colour, as SwiftUI
        // draws a .defaultAction button.
        XCTAssertEqual(window.defaultButtonCell?.title, localized("Buy Spinnet…"))
        XCTAssertEqual(buttons.first { $0.title == localized("Later") }?.keyEquivalent, "\u{1b}")
    }

    func testReturnBuys() throws {
        var buys = 0
        let controller = makeController(buy: { _ in buys += 1 })
        try sendKey("\r", code: 36, to: controller)
        XCTAssertEqual(buys, 1)
    }

    func testEscapeDismisses() throws {
        let controller = makeController(enterCode: { XCTFail("Escape entered a code") },
                                        buy: { _ in XCTFail("Escape bought Spinnet") })
        try sendKey("\u{1b}", code: 53, to: controller)
    }

    /// The CLI test host never becomes key, so the shortcut goes straight
    /// to the window's key-equivalent pass, which a key window runs first.
    private func sendKey(_ characters: String, code: UInt16, to controller: ActivationReminderWindowController) throws {
        let window = try XCTUnwrap(controller.window)
        defer { if window.isVisible { controller.close() } }
        controller.showWindow(nil)
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
        XCTAssertTrue(window.performKeyEquivalent(with: event))
        XCTAssertFalse(window.isVisible)
    }

    private func makeController(enterCode: @escaping () -> Void = {}, buy: @escaping (URL) -> Void = { _ in })
        -> ActivationReminderWindowController {
        _ = NSApplication.shared
        let activation = ActivationModel(isOfficialBuild: false, store: RecordedActivationStore(),
                                         defaults: .standard, purchaseURL: purchaseURL)
        return ActivationReminderWindowController(activation: activation, enterCode: enterCode, openURL: {
            buy($0)
            return true
        })
    }
}
