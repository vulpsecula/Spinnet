import XCTest
@testable import SpinnetCore

final class HomebrewCommandArgumentsTests: XCTestCase {
    func testTypedArgumentsKeepTheirReviewedGrammar() throws {
        XCTAssertEqual(try HomebrewCommandArguments.arguments(["command": .string("upgrade")]), ["upgrade"])
        XCTAssertEqual(try HomebrewCommandArguments.arguments(["command": .string("install"), "kind": .string("cask"), "package": .string("firefox")]), ["install", "--cask", "--", "firefox"])
        XCTAssertEqual(try HomebrewCommandArguments.arguments(["command": .string("adopt"), "package": .string("firefox")]), ["install", "--cask", "--adopt", "--", "firefox"])
        let query = "it's $(touch /tmp/should-not-run); a\"b"
        XCTAssertEqual(try HomebrewCommandArguments.arguments(["command": .string("search"), "package": .string(query)]), ["search", "--", query])
    }

    func testUnknownOperationsOptionsPathsAndPackageInjectionAreRefused() {
        let rejected: [[String: JSONValue]] = [
            ["command": .string("shell")], ["command": .string("install")],
            ["command": .string("install"), "package": .string("x; rm -rf x")],
            ["command": .string("update"), "argv": .array([])],
            ["command": .string("update"), "package": .string("x")],
            ["command": .string("search"), "package": .string("a\nb")],
            ["command": .string("services"), "action": .string("start")],
            ["command": .string("services"), "action": .string("list"), "package": .string("redis")],
            ["command": .string("untap"), "package": .string("--force")],
            ["command": .string("install"), "package": .string("/tmp/package")]
        ]
        for input in rejected { XCTAssertThrowsError(try HomebrewCommandArguments.arguments(input), "\(input)") }
    }
}
