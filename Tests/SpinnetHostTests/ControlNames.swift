import AppKit
import XCTest

/// The controls VoiceOver reads without a name: no label, title, title
/// element or placeholder. Help is read later, if at all, so it is no name.
/// AppKit exposes an NSControl through its cell, so a name set on the control
/// alone is never read: set it on the cell too.
@MainActor
func unnamedControls(in root: NSView) -> [String] {
    let controls: Set<NSAccessibility.Role> = [.button, .checkBox, .radioButton, .popUpButton, .menuButton, .slider, .textField,
                                               .textArea, .comboBox, .incrementor, .disclosureTriangle, .link]
    var found: [String] = [], seen = Set<ObjectIdentifier>()
    func isText(_ value: Any?) -> Bool {
        let text = (value as? NSAttributedString)?.string ?? value as? String ?? ""
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    func visit(_ element: Any, inside container: String?) {
        guard let object = element as? NSObject, let spoken = element as? NSAccessibilityProtocol,
              seen.insert(ObjectIdentifier(object)).inserted else { return }
        if (object as? NSView)?.isHiddenOrHasHiddenAncestor == true { return }
        let role = spoken.accessibilityRole()
        if role == .scrollBar { return }
        let isNamed = isText(spoken.accessibilityLabel()) || isText(spoken.accessibilityTitle())
            || spoken.accessibilityTitleUIElement() != nil || isText(spoken.accessibilityPlaceholderValue())
        // A text view is read with the name of the scroll view around it.
        if let role, controls.contains(role), !isNamed, !(role == .textArea && isText(container)) {
            let view = (object as? NSCell)?.controlView ?? object as? NSView
            found.append("\(role.rawValue) \(view.map { String(describing: type(of: $0)) } ?? String(describing: type(of: object)))"
                + " in \(view?.superview.map { String(describing: type(of: $0)) } ?? "?"), value \(spoken.accessibilityValue() ?? "none"),"
                + " help \(spoken.accessibilityHelp() ?? "none")")
        }
        let name = role == .scrollArea ? spoken.accessibilityLabel() : nil
        for child in spoken.accessibilityChildren() ?? [] { visit(child, inside: name) }
    }
    visit(root, inside: nil)
    return found
}

@MainActor
func assertControlsAreNamed(in root: NSView, _ surface: String, file: StaticString = #filePath, line: UInt = #line) {
    let unnamed = unnamedControls(in: root)
    XCTAssertEqual(unnamed, [], "\(surface): VoiceOver reads these without a name", file: file, line: line)
}
