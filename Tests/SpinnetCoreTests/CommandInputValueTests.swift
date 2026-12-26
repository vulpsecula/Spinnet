@testable import SpinnetCore
import XCTest

/// How a Command input reads as its configuration field's text and how
/// edited text goes back into it.
final class CommandInputValueTests: XCTestCase {
    func testAFieldEditKeepsAnObjectInputsOtherMembers() {
        let field = CommandConfigurationField(kind: .shortcut)
        let original: JSONValue = .object(["name": .string("Build project"), "input": .string("source tree")])

        XCTAssertEqual(CommandInputValue.presentation(of: original, field: field, hostServiceID: "system.runShortcut"),
                       "Build project")
        XCTAssertEqual(CommandInputValue.resolve(text: "Build project", field: field, hostServiceID: "system.runShortcut",
                                                 original: original), original)
        XCTAssertEqual(CommandInputValue.resolve(text: "Run project", field: field, hostServiceID: "system.runShortcut",
                                                 original: original),
                       .object(["name": .string("Run project"), "input": .string("source tree")]))

        let pathInput: JSONValue = .object(["path": .string("/tmp/report.txt"), "bookmark": .string("retained")])
        XCTAssertEqual(CommandInputValue.resolve(text: "/tmp/renamed.txt", field: CommandConfigurationField(kind: .file),
                                                 hostServiceID: "open.path", original: pathInput),
                       .object(["path": .string("/tmp/renamed.txt"), "bookmark": .string("retained")]))
    }

    /// The member an operation takes its value from is shown by its field,
    /// written back by it, and accepted as valid input.
    func testEachOperationsPrimaryMemberIsReadByItsFieldAndAccepted() throws {
        let fields: [(String, CommandConfigurationFieldKind, String)] = [
            ("open.url", .url, "https://example.com"), ("open.path", .file, "/tmp/a"), ("open.path", .folder, "/tmp"),
            ("open.application", .application, "com.apple.Safari"), ("system.runShortcut", .shortcut, "Build"),
            ("system.runService", .text, "Look Up"), ("clipboard.write", .multilineText, "Hello"), ("host.toast", .text, "Hello")
        ]
        for (id, kind, value) in fields {
            let key = try XCTUnwrap(HostServiceCatalogue.operation(id)?.primaryMember)
            let field = CommandConfigurationField(kind: kind)
            let input: JSONValue = .object([key: .string(value), "extra": .string("kept")])
            XCTAssertEqual(CommandInputValue.presentation(of: input, field: field, hostServiceID: id), value, id)
            XCTAssertEqual(CommandInputValue.resolve(text: "edited", field: field, hostServiceID: id, original: input),
                           .object([key: .string("edited"), "extra": .string("kept")]), id)
            let command = CommandDeclaration(id: CommandID("run"), title: "Run", configurationField: field, hostServiceID: id)
            XCTAssertNil(CommandInputValidation.problem(with: .object([key: .string(value)]), for: command, in: nil), id)
        }
    }

    func testAToggleReadsABooleanAStringOrItsFirstToggleMember() {
        XCTAssertEqual(CommandInputValue.isOn(.bool(true)), true)
        XCTAssertEqual(CommandInputValue.isOn(.string("FALSE")), false)
        XCTAssertEqual(CommandInputValue.isOn(.object(["checked": .bool(true)])), true)
        XCTAssertNil(CommandInputValue.isOn(.object(["other": .bool(true)])))

        let toggle = CommandConfigurationField(kind: .toggle)
        let original: JSONValue = .object(["enabled": .bool(false), "label": .string("kept")])
        XCTAssertEqual(CommandInputValue.presentation(of: original, field: toggle, hostServiceID: nil), "false")
        XCTAssertEqual(CommandInputValue.resolve(text: "true", field: toggle, hostServiceID: nil, original: original),
                       .object(["enabled": .bool(true), "label": .string("kept")]))
        XCTAssertEqual(CommandInputValue.resolve(text: "true", field: toggle, hostServiceID: nil, original: nil), .bool(true))
    }
}
