import AppKit
import XCTest

extension XCTestCase {
    func assertFollowsTheIconRule(_ menu: NSMenu, file: StaticString = #filePath, line: UInt = #line) {
        let groups = menu.items.split { $0.isSeparatorItem }.map { group in
            group.filter { item in
                if #available(macOS 14.0, *), item.isSectionHeader { return false }
                return item.view == nil
            }
        }
        for group in groups where !group.isEmpty {
            let titles = group.map(\.title).joined(separator: ", ")
            XCTAssertEqual(Set(group.map { $0.image != nil }).count, 1, "Icons for all or none of: \(titles)", file: file, line: line)
        }
        for item in groups.joined() {
            let removes = ["Remove", "Delete", "Uninstall", "Clear"].contains { item.title.hasPrefix($0) }
            if removes { XCTAssertNotNil(item.image, "\(item.title) has its icon", file: file, line: line) }
            if #available(macOS 27.0, *), item.image != nil {
                XCTAssertEqual(item.preferredImageVisibility, .visible, "macOS hides \(item.title)'s icon", file: file, line: line)
            }
        }
    }
}
