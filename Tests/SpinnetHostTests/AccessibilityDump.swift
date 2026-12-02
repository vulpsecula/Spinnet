import AppKit

@MainActor
func accessibilityDump(of root: NSView) -> String {
    var lines: [String] = []
    var seen = Set<ObjectIdentifier>()
    // Each element's frame, in points from the root's top-left corner,
    // so a layout that moved shows even where the words did not change.
    let rootFrame = root.window.map { $0.convertToScreen(root.convert(root.bounds, to: nil)) } ?? .zero
    func frame(_ object: NSObject) -> String {
        guard object.responds(to: NSSelectorFromString("accessibilityFrame")),
              let rect = (object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue, rect != .zero else { return "" }
        func number(_ value: CGFloat) -> String { String(format: "%.1f", value) }
        return " @\(number(rect.minX - rootFrame.minX)),\(number(rootFrame.maxY - rect.maxY)),"
            + "\(number(rect.width)),\(number(rect.height))"
    }
    let attributeValue = NSSelectorFromString("accessibilityAttributeValue:")
    let childrenMethod = NSSelectorFromString("accessibilityChildren")
    // SwiftUI's elements answer only the method interface, AppKit's
    // both; the attribute is read first, then the method.
    let methods = ["AXRole": "accessibilityRole", "AXSubrole": "accessibilitySubrole",
                   "AXDescription": "accessibilityLabel", "AXTitle": "accessibilityTitle",
                   "AXValue": "accessibilityValue", "AXHelp": "accessibilityHelp",
                   "AXEnabled": "accessibilityEnabled", "AXCustomActions": "accessibilityCustomActions"]
    func attribute(_ object: NSObject, _ name: String) -> Any? {
        if object.responds(to: attributeValue),
           let value = object.perform(attributeValue, with: NSAccessibility.Attribute(rawValue: name))?.takeUnretainedValue() {
            return value
        }
        guard let key = methods[name] else { return nil }
        let getter = name == "AXEnabled" ? "isAccessibilityEnabled" : key
        return object.responds(to: NSSelectorFromString(getter)) ? object.value(forKey: key) : nil
    }
    func text(_ value: Any?) -> String? {
        guard let value else { return nil }
        let string: String
        switch value {
        case let attributed as NSAttributedString: string = attributed.string
        case let plain as String: string = plain
        case let number as NSNumber: string = number.stringValue
        default: return nil
        }
        guard !string.isEmpty else { return nil }
        let line = string.replacingOccurrences(of: "\n", with: "⏎").replacingOccurrences(of: "\"", with: "\\\"")
        return line.count > 90 ? String(line.prefix(90)) + "…" : line
    }
    let plainGroups: Set<String> = ["AXGroup", "AXUnknown", "AXSplitGroup", "AXLayoutArea", "?"]
    let controls: Set<String> = ["AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton",
                                 "AXSlider", "AXTextField", "AXTextArea", "AXComboBox", "AXIncrementor",
                                 "AXSegmentedControl", "AXDisclosureTriangle", "AXLink", "AXRow", "AXCell"]
    func visit(_ element: Any) {
        guard lines.count < 4000, let object = element as? NSObject,
              seen.insert(ObjectIdentifier(object)).inserted else { return }
        if let view = object as? NSView, view.isHiddenOrHasHiddenAncestor { return }
        let role = text(attribute(object, "AXRole")) ?? "?"
        if role == "AXScrollBar" { return }
        var parts: [String] = []
        if let label = text(attribute(object, "AXDescription")) { parts.append("label=\"\(label)\"") }
        if let title = text(attribute(object, "AXTitle")) { parts.append("title=\"\(title)\"") }
        if let value = text(attribute(object, "AXValue")) { parts.append("value=\"\(value)\"") }
        if let help = text(attribute(object, "AXHelp")) { parts.append("help=\"\(help)\"") }
        let custom = (attribute(object, "AXCustomActions") as? [Any] ?? []).compactMap { action -> String? in
            (action as? NSAccessibilityCustomAction)?.name ?? text((action as? NSDictionary)?["AXCustomActionName"])
        }
        let plainGroup = plainGroups.contains(role)
        if !plainGroup || !parts.isEmpty || !custom.isEmpty {
            var line = role
            if let subrole = text(attribute(object, "AXSubrole")), !plainGroup { line += "/" + subrole }
            if !parts.isEmpty { line += " " + parts.joined(separator: " ") }
            if controls.contains(role), (attribute(object, "AXEnabled") as? NSNumber)?.boolValue == false {
                line += " disabled"
            }
            if !custom.isEmpty { line += " actions=[\(custom.joined(separator: ", "))]" }
            lines.append(line + frame(object))
        }
        // SwiftUI answers some elements' children only through the
        // method interface, so both are read; `seen` drops repeats.
        let listed = attribute(object, "AXChildren") as? [Any] ?? []
        let returned = (object.responds(to: childrenMethod)
            ? object.perform(childrenMethod)?.takeUnretainedValue() as? [Any] : nil) ?? []
        for child in listed + returned { visit(child) }
    }
    visit(root)
    return lines.joined(separator: "\n") + "\n"
}
