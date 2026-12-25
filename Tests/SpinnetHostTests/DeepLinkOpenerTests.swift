import Foundation
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class DeepLinkOpenerTests: XCTestCase {
    private let link = DeepLink(bundleID: "com.example.capture", applicationName: "Capture Example",
                                url: URL(string: "capture-example://grab/area")!)

    private let app = URL(fileURLWithPath: "/Applications/Capture Example.app")

    func testALinkOpensInItsOwnAppWithoutBringingItForward() throws {
        var opened: [(url: URL, app: URL, activates: Bool)] = []
        let opener = DeepLinkOpener(
            applicationURL: { _ in URL(fileURLWithPath: "/Applications/Other Copy.app") },
            handler: { [app] _ in .init(application: app, bundleID: "com.example.capture") },
            open: { opened.append(($0, $1, $2)); return true }
        )

        try opener.open(link)

        XCTAssertEqual(opened.map(\.url), [link.url])
        XCTAssertEqual(opened.map(\.app), [app], "the App that was checked, not whichever handles the scheme by then")
        XCTAssertEqual(opened.map(\.activates), [false], "the frontmost app keeps its window and scroll context")
    }

    /// A manifest's bundle IDs are kept in lower case, while an App reports
    /// its own as it is written.
    func testALinkOpensInAnAppWhoseBundleIDHasCapitals() throws {
        var opened: [URL] = []
        let opener = DeepLinkOpener(
            applicationURL: { [app] _ in app },
            handler: { [app] _ in .init(application: app, bundleID: "com.Example.Capture") },
            open: { url, _, _ in opened.append(url); return true }
        )

        try opener.open(link)

        XCTAssertEqual(opened, [link.url])
    }

    func testAMissingAppAndAnotherHandlerOpenNothingAndSayWhy() {
        var opened: [URL] = []
        let missing = DeepLinkOpener(applicationURL: { _ in nil }, handler: { _ in nil },
                                     open: { url, _, _ in opened.append(url); return true })
        XCTAssertThrowsError(try missing.open(link)) { error in
            XCTAssertEqual(error as? PluginHostServiceError,
                           .externalAppMissing("Install Capture Example to use Capture Example Commands"))
        }

        // The scheme must belong to the declared app: another app that claims
        // it, or none, receives nothing.
        for handler in [nil, "com.example.impostor"] {
            let other = DeepLinkOpener(
                applicationURL: { [app] _ in app },
                handler: { _ in handler.map { .init(application: URL(fileURLWithPath: "/Applications/Impostor.app"), bundleID: $0) } },
                open: { url, _, _ in opened.append(url); return true }
            )
            XCTAssertThrowsError(try other.open(link)) { error in
                XCTAssertEqual(error as? PluginHostServiceError, .externalAppOperationUnsupported(
                    "Capture Example does not open capture-example: links; update Capture Example or turn on "
                        + "its URL scheme in its settings, then try again"
                ))
            }
        }
        XCTAssertTrue(opened.isEmpty)
    }
}
