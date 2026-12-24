import SpinnetCore
import XCTest
@testable import SpinnetHost

/// What each Plugin reaches, in the words Privacy & Permissions uses.
final class PluginReachTests: XCTestCase {
    private func grant(_ capability: PluginCapability, _ decision: PluginCapabilityGrantDecision = .granted) -> PluginCapabilityGrant {
        PluginCapabilityGrant(pluginID: PluginID("a"), pluginVersion: "1", capability: capability, decision: decision)
    }

    private func reach(_ name: String, _ grants: PluginCapabilityGrant...) -> PluginReach {
        PluginReach(pluginID: PluginID(name), name: name, grants: grants)
    }

    func testCapabilitiesThatBelongTogetherReadAsOne() {
        let phrase = { (capabilities: [PluginCapability]) in PluginReach.phrase(capabilities.map { self.grant($0) }) }
        XCTAssertEqual(phrase([.readCurrentClipboard, .readSelectedText]), "Selected text and clipboard")
        XCTAssertEqual(phrase([.writeClipboard, .readSelectedText]), "Selected text, writes to the clipboard")
        XCTAssertEqual(phrase([.readFrontmostApp, .quitFrontmostApp]), "Sees and quits the App in front")
        XCTAssertEqual(phrase([.openURL, .openLocalPath]), "Opens links, files and folders")
        XCTAssertEqual(phrase([.readReviewedTools, .runReviewedToolTasks]), "Reads installed packages, asks to run Homebrew Tasks")
    }

    /// Every Capability says something, so none can be granted unseen.
    func testEveryCapabilityHasWords() {
        for capability in PluginCapability.allCases {
            XCTAssertFalse(PluginReach.phrase([grant(capability)]).isEmpty, capability.rawValue)
        }
    }

    func testARowSaysWhatIsReachedNowOrWouldBe() {
        let partly = reach("A", grant(.readSelectedText), grant(.writeClipboard, .denied))
        XCTAssertTrue(partly.isOn)
        XCTAssertEqual(partly.detail(), "Selected text")
        let off = reach("A", grant(.readSelectedText, .denied), grant(.writeClipboard, .denied))
        XCTAssertFalse(off.isOn)
        XCTAssertEqual(off.detail(), "Selected text, writes to the clipboard")
    }

    /// Turning on what an update asks for leaves an earlier refusal alone.
    func testTheSwitchDecidesOnlyWhatIsAskedWhileSomethingIs() {
        let asking = reach("A", grant(.readSelectedText, .denied), grant(.writeClipboard, .notDetermined))
        XCTAssertTrue(asking.isPending)
        XCTAssertEqual(asking.switched, [.writeClipboard])
        let off = reach("A", grant(.readSelectedText, .denied), grant(.writeClipboard, .denied))
        XCTAssertEqual(off.switched, [.readSelectedText, .writeClipboard])
    }

    func testAGroupNamesItsPluginsAndPutsARequestFirst() {
        let on = { (name: String) in self.reach(name, self.grant(.readSelectedText)) }
        XCTAssertEqual(PluginReach.line([on("Bob"), on("Homebrew")]).text, "Bob and Homebrew")
        XCTAssertEqual(PluginReach.line([on("A"), on("B"), on("C"), on("D")]).text, "A, B and 2 more")
        XCTAssertEqual(PluginReach.line([reach("A", grant(.readSelectedText, .denied))]).text, "No Plugin")
        let asking = PluginReach.line([on("Bob"), reach("Homebrew", grant(.readSelectedText, .notDetermined))])
        XCTAssertEqual(asking.text, "Homebrew asks for more access")
        XCTAssertTrue(asking.asks)
    }
}
