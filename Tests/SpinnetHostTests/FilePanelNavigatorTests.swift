import AppKit
import XCTest
import SpinnetCore
@testable import SpinnetHost

/// Go to a folder in the Open or Save panel in front, over a recorded App.
final class FilePanelNavigatorTests: XCTestCase {
    /// An App with a panel, as Accessibility describes it. The panel answers
    /// ⇧⌘G and Return as the macOS one does.
    private final class App {
        let application = AXUIElementCreateApplication(41)
        let document = AXUIElementCreateApplication(42)
        let panel = AXUIElementCreateApplication(43)
        let goTo = AXUIElementCreateApplication(44)
        let field = AXUIElementCreateApplication(45)
        /// The file list, which the panel's own process draws.
        let files = AXUIElementCreateApplication(46)
        var showsFiles = true, processAnswers = true
        var routes: [pid_t?] = []
        var identifier: String? = "open-panel"
        var isSheet = false
        /// Some Apps report the sheet as focused, others the window under it.
        var focusesSheets = true
        var trusted = true, frontmost: pid_t = 41, exists = true, answersKeys = true, fieldIsWritable = true
        var asking = false
        var value = "/Applications/"
        var keys: [FilePanelNavigator.Key] = []
        var shownFolder: String?
        var clock: TimeInterval = 0
        var onKey: () -> Void = {}

        private func sheets(on element: AXUIElement) -> [AXUIElement] {
            if CFEqual(element, document) { return isSheet && identifier != nil ? [panel] : [] }
            return CFEqual(element, panel) && asking ? [goTo] : []
        }

        private func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
            switch name {
            case kAXFocusedWindowAttribute:
                if asking && focusesSheets { return goTo }
                return identifier == nil || (isSheet && !focusesSheets) ? document : panel
            case kAXFocusedUIElementAttribute: return asking ? field : nil
            case kAXParentAttribute:
                if CFEqual(element, goTo) { return panel }
                return CFEqual(element, panel) && isSheet ? document : application
            case kAXRoleAttribute:
                if CFEqual(element, application) { return kAXApplicationRole as CFString }
                if CFEqual(element, field) { return kAXTextFieldRole as CFString }
                return (CFEqual(element, goTo) || CFEqual(element, panel) && isSheet ? kAXSheetRole : kAXWindowRole) as CFString
            case kAXIdentifierAttribute:
                if CFEqual(element, goTo) { return "GoToWindow" as CFString }
                return CFEqual(element, panel) ? identifier as CFString? : nil
            case kAXChildrenAttribute:
                return (sheets(on: element) + (CFEqual(element, panel) && showsFiles ? [files] : [])) as CFArray
            case kAXValueAttribute: return value as CFString
            default: return nil
            }
        }

        private func press(_ key: FilePanelNavigator.Key, _ process: pid_t?) -> Bool {
            keys.append(key)
            routes.append(process)
            guard answersKeys, process == nil || processAnswers else { return true }
            switch key {
            case .goToFolder: asking = true
            case .selectAll: value = ""
            case .text(let text): value += text
            case .confirm: asking = false; shownFolder = value
            }
            onKey()
            return true
        }

        func go(to path: String) throws -> Bool {
            var native = HostAccessibility.Native()
            native.trusted = { self.trusted }
            native.processIdentifier = { CFEqual($0, self.files) ? 46 : 41 }
            native.timeout = { _, _ in .success }
            native.copy = { element, name in
                self.attribute(name as String, of: element).map { (.success, $0) } ?? (.noValue, nil)
            }
            native.set = { _, _, value in
                guard self.fieldIsWritable else { return .attributeUnsupported }
                self.value = value as! String
                return .success
            }
            return try FilePanelNavigator(environment: .init(
                accessibility: HostAccessibility(native: native), frontmost: { self.frontmost },
                folderExists: { _ in self.exists }, post: press, pause: { self.clock += $0 }, now: { self.clock }
            )).goToFolder(URL(fileURLWithPath: path, isDirectory: false))
        }
    }

    func testEveryKindOfPanelGoesToTheFolder() throws {
        for identifier in ["open-panel", "save-panel"] {
            for isSheet in [false, true] {
                for focusesSheets in [false, true] {
                    let app = App()
                    (app.identifier, app.isSheet, app.focusesSheets) = (identifier, isSheet, focusesSheets)
                    let kind = "\(identifier) sheet=\(isSheet) focused=\(focusesSheets)"
                    XCTAssertTrue(try app.go(to: "/Users/me/My Work"), kind)
                    XCTAssertEqual(app.shownFolder, "/Users/me/My Work/", "\(kind): without the slash a Save panel stops one folder short")
                    XCTAssertEqual(app.keys, [.goToFolder, .confirm], kind)
                }
            }
        }
        let root = App()
        XCTAssertTrue(try root.go(to: "/"))
        XCTAssertEqual(root.shownFolder, "/")
    }

    /// Keys posted as the keyboard's own reach global shortcuts, and whatever
    /// App comes forward meanwhile.
    func testTheKeysGoOnlyToThePanelsProcess() throws {
        for isSheet in [false, true] {
            let app = App()
            app.isSheet = isSheet
            app.fieldIsWritable = false
            XCTAssertTrue(try app.go(to: "/Library"))
            XCTAssertEqual(Set(app.routes), [46])
        }
    }

    func testAPanelWhoseProcessCannotBeReachedGetsTheKeyboard() throws {
        let hidden = App()
        hidden.showsFiles = false
        XCTAssertTrue(try hidden.go(to: "/Library"))
        XCTAssertEqual(hidden.routes, [nil, nil])

        let silent = App()
        silent.processAnswers = false
        XCTAssertTrue(try silent.go(to: "/Library"))
        XCTAssertEqual(silent.keys, [.goToFolder, .goToFolder, .confirm])
        XCTAssertEqual(silent.routes, [46, nil, nil])
        XCTAssertEqual(silent.shownFolder, "/Library/")
    }

    func testAnyOtherWindowIsLeftAlone() throws {
        for identifier in [nil, "", "main"] as [String?] {
            let app = App()
            app.identifier = identifier
            app.exists = false
            XCTAssertFalse(try app.go(to: "/Users/me"))
            XCTAssertEqual(app.keys, [])
        }
    }

    func testAFieldThatIsOpenAlreadyIsUsed() throws {
        let app = App()
        app.asking = true
        XCTAssertTrue(try app.go(to: "/Library"))
        XCTAssertEqual(app.keys, [.confirm])
        XCTAssertEqual(app.shownFolder, "/Library/")
    }

    func testAFieldThatCannotBeWrittenIsTypedInto() throws {
        let app = App()
        app.fieldIsWritable = false
        let path = "/Users/me/" + String(repeating: "资料夹👩‍👩‍👧 ", count: 6) + "end"
        XCTAssertTrue(try app.go(to: path))
        XCTAssertEqual(app.shownFolder, path + "/")
        XCTAssertEqual(Array(app.keys.prefix(2)), [.goToFolder, .selectAll])
        for case .text(let chunk) in app.keys { XCTAssertLessThanOrEqual(chunk.utf16.count, HostTextInserter.maximumUnitsPerEvent) }
    }

    func testNothingIsPressedWithoutPermissionOrAFolder() {
        let refused = App()
        refused.trusted = false
        XCTAssertThrowsError(try refused.go(to: "/Library")) {
            XCTAssertEqual($0 as? PluginHostServiceError, .systemPermissionDenied(.accessibility))
        }
        let missing = App()
        missing.exists = false
        XCTAssertThrowsError(try missing.go(to: "/Nowhere"))
        XCTAssertEqual(refused.keys + missing.keys, [])
    }

    /// Return in another App's window could send or delete something.
    func testAnAppThatComesForwardGetsNoKeys() {
        let app = App()
        app.onKey = { app.frontmost = 99 }
        XCTAssertThrowsError(try app.go(to: "/Library"))
        XCTAssertEqual(app.keys, [.goToFolder])
    }

    func testAPanelThatDoesNotAnswerFailsInTime() {
        let app = App()
        app.answersKeys = false
        XCTAssertThrowsError(try app.go(to: "/Library"))
        XCTAssertEqual(app.keys, [.goToFolder, .goToFolder])
        XCTAssertLessThan(app.clock, 3.5)
    }
}
