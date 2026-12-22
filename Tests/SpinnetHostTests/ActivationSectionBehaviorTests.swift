import AppKit
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class ActivationSectionBehaviorTests: XCTestCase {
    func testSubmittingTheCodeFieldActivatesWithoutInsertingANewline() throws {
        let fixture = try AboutPageFixture()
        let model = fixture.activation()
        let card = ActivationSectionView(activation: model, openURL: { _ in true })
        let window = mountAboutView(card, width: 640, height: 250)
        defer { window.close() }
        let editor = try XCTUnwrap(card.aboutDescendants(of: NSTextView.self).first)
        let code = try fixture.validCode()
        editor.insertText(code, replacementRange: NSRange(location: 0, length: 0))
        card.layoutSubtreeIfNeeded()
        XCTAssertEqual(model.codeDraft, code)
        let enter = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        editor.keyDown(with: enter)
        XCTAssertEqual(fixture.store.savedCode, code)
        XCTAssertEqual(model.codeDraft, "")
        XCTAssertFalse(editor.string.contains(where: \.isNewline))
    }

    func testActivateFollowsTheDraftAndBuyOpensThePurchaseURL() throws {
        let fixture = try AboutPageFixture()
        let model = fixture.activation(purchaseURL: fixture.purchaseURL)
        var opened: [URL] = []
        let card = ActivationSectionView(activation: model) { opened.append($0); return true }
        let window = mountAboutView(card, width: 640, height: 250)
        defer { window.close() }
        let activate = try XCTUnwrap(card.aboutDescendants(of: PanelPillButton.self).first { $0.title == "Activate" })
        let buy = try XCTUnwrap(card.aboutDescendants(of: PanelPillButton.self).first { $0.title == "Buy Spinnet…" })
        let editor = try XCTUnwrap(card.aboutDescendants(of: NSTextView.self).first)
        let status = try XCTUnwrap(card.aboutDescendants(of: HostLabel.self).first { $0.accessibilityHelp() == model.statusText })
        XCTAssertEqual(status.text, "Trial")
        // The About board: Buy and Activate alone; Activate brings the field.
        let field = try XCTUnwrap(editor.enclosingScrollView?.superview)
        XCTAssertTrue(field.isHidden)
        XCTAssertTrue(activate.isEnabled)
        XCTAssertEqual(activate.keyEquivalent, "")
        XCTAssertEqual(activate.frame.maxX, card.convert(card.bounds, to: activate.superview).maxX - HostStyle.Settings.Space.s4,
                       accuracy: 1)
        activate.performClick(nil)
        card.layoutSubtreeIfNeeded()
        XCTAssertFalse(field.isHidden)
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertNil(fixture.store.savedCode)
        XCTAssertFalse(activate.isEnabled)
        model.codeDraft = " \t "
        card.layoutSubtreeIfNeeded()
        XCTAssertFalse(activate.isEnabled)

        buy.performClick(nil)
        XCTAssertEqual(opened, [fixture.purchaseURL])

        let code = try fixture.validCode()
        model.codeDraft = code
        card.layoutSubtreeIfNeeded()
        XCTAssertEqual(editor.string, code)
        XCTAssertTrue(activate.isEnabled)
        XCTAssertEqual(activate.keyEquivalent, "\r")
        XCTAssertTrue(window.defaultButtonCell === activate.cell)
        activate.performClick(nil)
        card.layoutSubtreeIfNeeded()
        XCTAssertEqual(fixture.store.savedCode, code)
        XCTAssertEqual(status.accessibilityValue() as? String, model.statusText)
        XCTAssertTrue(activate.isHiddenOrHasHiddenAncestor)
        XCTAssertNil(window.defaultButtonCell)
        XCTAssertTrue(card.aboutDescendants(of: HostLabel.self).contains { $0 === status })
    }

    func testAppearingRefreshesAndNotificationFocusesTheCodeField() throws {
        let fixture = try AboutPageFixture()
        let model = fixture.activation()
        XCTAssertEqual(model.state, .trial(daysLeft: 30))
        fixture.now += 24 * 60 * 60
        let card = ActivationSectionView(activation: model, openURL: { _ in true })
        let window = mountAboutView(card, width: 640, height: 250)
        defer { window.close() }
        XCTAssertEqual(model.state, .trial(daysLeft: 29))
        let field = try XCTUnwrap(card.aboutDescendants(of: NSTextView.self).first)
        NotificationCenter.default.post(name: ActivationModel.focusCodeField, object: nil)
        XCTAssertTrue(window.firstResponder === field)
    }
}

@MainActor
final class AboutSettingsPageBehaviorTests: XCTestCase {
    func testSourceAndReleaseControlsAndInPlaceModelUpdates() throws {
        let fixture = try AboutPageFixture()
        let releases = fixture.releases
        let activation = fixture.activation(isOfficial: false)
        let metadata = ApplicationMetadata.current
        var opened: [URL] = []
        var checks = 0
        releases.openReleasePage = { opened.append($0) }
        releases.checkRelease = { checks += 1; return .newer(fixture.release) }
        let page = AboutSettingsPageView(metadata: metadata, activation: activation, releases: releases) {
            opened.append($0)
            return true
        }
        let window = mountAboutView(page, width: 1036, height: 736)
        defer { window.close() }
        let source = try XCTUnwrap(page.aboutDescendants(of: NSButton.self).first { $0.title == "Source on GitHub" })
        let check = try XCTUnwrap(page.aboutDescendants(of: PanelPillButton.self).first { $0.title == "Check Now" })
        let release = try XCTUnwrap(page.aboutDescendants(of: PanelPillButton.self).first { $0.title == "View Release" })
        let toggle = try XCTUnwrap(page.aboutDescendants(of: NSSwitch.self).first)
        let summary = try XCTUnwrap(page.aboutDescendants(of: HostLabel.self).first { $0.text == releases.summary })
        XCTAssertTrue(release.isHidden)
        source.performClick(nil)
        check.performClick(nil)
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(checks, 1)
        XCTAssertFalse(release.isHidden)
        XCTAssertEqual(summary.text, releases.summary)
        release.performClick(nil)
        XCTAssertEqual(opened, [metadata.sourceURL, fixture.release.page])

        toggle.state = .off
        XCTAssertTrue(toggle.sendAction(toggle.action, to: toggle.target))
        XCTAssertFalse(releases.checksAutomatically)
        releases.checksAutomatically = true
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(toggle.state, .on)
        XCTAssertTrue(page.aboutDescendants(of: NSSwitch.self).contains { $0 === toggle })
        for view in page.aboutDescendants(of: NSView.self) where !view.isHiddenOrHasHiddenAncestor {
            XCTAssertFalse(view.hasAmbiguousLayout, "\(type(of: view))")
        }
    }
}

@MainActor
private func mountAboutView(_ view: NSView, width: CGFloat, height: CGFloat) -> NSWindow {
    let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled],
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let container = HostView()
    container.pinGeneralContent(view)
    window.contentView = container
    container.layoutSubtreeIfNeeded()
    return window
}

extension NSView {
    fileprivate func aboutDescendants<View: NSView>(of type: View.Type) -> [View] {
        ((self as? View).map { [$0] } ?? []) + subviews.flatMap { $0.aboutDescendants(of: type) }
    }
}
