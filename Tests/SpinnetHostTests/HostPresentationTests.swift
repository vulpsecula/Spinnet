import AppKit
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

final class HostPresentationTests: XCTestCase {
    @MainActor
    func testSheetUpdatePresentsOnceAndClosesWithoutUserDismiss() throws {
        let parent = makeParentWindow()
        defer { parent.close() }
        let controller = try XCTUnwrap(parent.contentViewController)
        let didDismiss = expectation(description: "Programmatic dismissal completed")
        let presenter = HostSheetPresenter(onUserDismiss: { XCTFail("Programmatic dismissal reported as user dismissal") },
                                           onDidDismiss: { didDismiss.fulfill() })
        var makeCount = 0
        let content = makeContent()

        presenter.update(isPresented: true, over: controller) {
            makeCount += 1
            return content
        }
        let sheet = try XCTUnwrap(content.view.window)
        XCTAssertTrue(presenter.isPresented)
        XCTAssertTrue(sheet.sheetParent === parent)
        presenter.update(isPresented: true, over: controller) {
            makeCount += 1
            return makeContent()
        }
        XCTAssertEqual(makeCount, 1)
        XCTAssertTrue(sheet.sheetParent === parent)

        presenter.update(isPresented: false, over: controller) {
            XCTFail("Made a sheet while closing")
            return makeContent()
        }
        wait(for: [didDismiss], timeout: 2)
        XCTAssertFalse(presenter.isPresented)
        XCTAssertNil(sheet.sheetParent)
    }

    @MainActor
    func testEscapeDismissesTheSheetAsAUserAction() throws {
        let parent = makeParentWindow()
        defer { parent.close() }
        let controller = try XCTUnwrap(parent.contentViewController)
        let didDismiss = expectation(description: "Escape dismissal completed")
        var callbacks: [String] = []
        let presenter = HostSheetPresenter(onUserDismiss: { callbacks.append("user") }, onDidDismiss: {
            callbacks.append("done")
            didDismiss.fulfill()
        })
        let content = makeContent()
        presenter.update(isPresented: true, over: controller) { content }
        let sheet = try XCTUnwrap(content.view.window)
        XCTAssertTrue(sheet.sheetParent === parent)
        sheet.sendEvent(try escape(in: sheet))

        wait(for: [didDismiss], timeout: 2)
        XCTAssertEqual(callbacks, ["user", "done"])
        XCTAssertFalse(presenter.isPresented)
        XCTAssertNil(sheet.sheetParent)
    }

    @MainActor
    func testEscapeWhileAnInputMethodComposesStaysWithTheComposition() throws {
        let parent = makeParentWindow()
        defer { parent.close() }
        let controller = try XCTUnwrap(parent.contentViewController)
        let presenter = HostSheetPresenter(onUserDismiss: { XCTFail("Escape during composition closed the sheet") })
        let content = makeContent()
        let field = ComposingTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        content.view.addSubview(field)
        presenter.update(isPresented: true, over: controller) { content }
        let sheet = try XCTUnwrap(content.view.window)
        XCTAssertTrue(sheet.makeFirstResponder(field))

        sheet.sendEvent(try escape(in: sheet))

        XCTAssertEqual(field.escapes, 1)
        XCTAssertTrue(presenter.isPresented)
        presenter.update(isPresented: false, over: controller) { content }
    }

    @MainActor
    func testAPopoverIsGoneAsSoonAsItCloses() throws {
        let parent = makeParentWindow()
        defer { parent.close() }
        let view = try XCTUnwrap(parent.contentView)
        var userCloses = 0
        let presenter = HostPopoverPresenter { userCloses += 1 }
        func show() throws -> NSPopover {
            presenter.update(isShown: false, relativeTo: view, preferredEdge: .maxY) { makeContent() }
            presenter.update(isShown: true, relativeTo: view, preferredEdge: .maxY) { makeContent() }
            let popover = try XCTUnwrap(presenter.popover)
            // A headless run shows popovers without animation; the App does not.
            popover.animates = true
            XCTAssertTrue(popover.isShown)
            return popover
        }

        let closedByUser = try show()
        closedByUser.performClose(nil)
        XCTAssertFalse(closedByUser.isShown, "Still closing: a sheet dismissed now would show again")
        XCTAssertEqual(userCloses, 1)

        let closedByHost = try show()
        presenter.update(isShown: false, relativeTo: view, preferredEdge: .maxY) { makeContent() }
        XCTAssertFalse(closedByHost.isShown, "Still closing: a sheet dismissed now would show again")
        XCTAssertEqual(userCloses, 1)
    }

    @MainActor
    func testAlertMapsRolesAndDefaultButton() {
        _ = NSApplication.shared
        let alert = HostAlertPresenter.makeAlert(HostAlertContent(title: "Remove Plugin?", message: "Confirm the change.", buttons: [
            .init(title: "Keep", role: .cancel, id: "keep"),
            .init(title: "Help", id: "help"),
            .init(title: "Remove", role: .destructive, isDefault: true, id: "remove")
        ]))

        XCTAssertEqual(alert.messageText, "Remove Plugin?")
        XCTAssertEqual(alert.informativeText, "Confirm the change.")
        XCTAssertEqual(alert.buttons.map(\.title), ["Keep", "Help", "Remove"])
        XCTAssertEqual(alert.buttons.map(\.keyEquivalent), ["\u{1B}", "", "\r"])
        XCTAssertEqual(alert.buttons.map(\.hasDestructiveAction), [false, false, true])
        XCTAssertTrue(alert.window.defaultButtonCell === alert.buttons.last?.cell)
    }

    @MainActor
    private func escape(in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: window.windowNumber, context: nil, characters: "\u{1B}",
                                       charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
    }

    private final class ComposingTextView: NSTextView {
        private(set) var escapes = 0
        override func hasMarkedText() -> Bool { true }
        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 { escapes += 1 } else { super.keyDown(with: event) }
        }
    }

    @MainActor
    private func makeParentWindow() -> NSWindow {
        _ = NSApplication.shared
        let window = HostWindow(contentViewController: makeContent())
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        return window
    }

    @MainActor
    private func makeContent() -> NSViewController {
        let controller = NSViewController()
        controller.view = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 120))
        return controller
    }
}
