import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class PluginKitTwinTests: XCTestCase {
    func testFieldBox() throws {
        for (accent, focused) in [(nil, false), (nil, true), (.some(.teal), true)]
            + PluginViewAccent.allCases.map({ (Optional($0), false) }) {
            try checkAppearance("plugin-field/\(accent?.rawValue ?? "quiet")/focused=\(focused)") {
                FieldBoxFixture(accent: accent, focused: focused)
            }
        }
    }

    func testFieldBoxWithSearchField() throws {
        try checkAppearance("plugin-field/clipboard-search", width: 220) {
            let container = HostView()
            Self.embed(PluginFieldBoxView(), in: container, fillWidth: true)
            let search = PlainSearchField(string: "")
            search.placeholderString = "Search"
            search.isBordered = false
            search.drawsBackground = false
            search.focusRingType = .none
            search.font = .systemFont(ofSize: 13)
            let icon = HostIconView(.magnifyingGlass, size: 14, color: .secondaryLabelColor)
            for view in [icon, search] as [NSView] {
                view.translatesAutoresizingMaskIntoConstraints = false
                container.addSubview(view)
            }
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
                icon.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                search.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 4),
                search.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
                search.topAnchor.constraint(equalTo: container.topAnchor, constant: 7),
                search.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -7)
            ])
            return container
        }
    }

    func testShortcutChip() throws {
        for text in ["⌘1", "⌥⇧K"] {
            try checkAppearance("plugin-chip/\(text)") {
                PluginShortcutChipView(text: text)
            }
        }
    }

    func testActionButton() throws {
        for prominent in [false, true] {
            for label in [
                ActionLabel("Insert"), ActionLabel("Insert", target: "Notes"),
                ActionLabel("Insert", chip: "⌘1"), ActionLabel("Insert", target: "Notes", chip: "⌘1")
            ] {
                try checkAppearance("plugin-action/target=\(label.target != nil)/chip=\(label.chip != nil)/prominent=\(prominent)") {
                    label.native(prominent: prominent)
                }
            }
        }
    }

    func testDisabledActionButton() throws {
        for prominent in [false, true] {
            let label = ActionLabel("Insert", target: "Notes", chip: "⌘1")
            try checkAppearance("plugin-action/disabled/prominent=\(prominent)") {
                let button = label.native(prominent: prominent)
                button.isEnabled = false
                return button
            }
        }
    }

    /// A view wider than the flow overflows it, and the flow reports no more
    /// than the width it was given, as SwiftUI's layout does.
    func testFlowLayoutWithAnOverwideView() throws {
        let labels = [ActionLabel("Insert the selected text"), ActionLabel("Copy")]
        try checkAppearance("plugin-flow/overwide", width: 120) {
            let flow = HostFlowView()
            for label in labels { flow.addArrangedSubview(label.native(prominent: false)) }
            return flow
        }
    }

    func testMarkdown() throws {
        let examples = [
            ("inline", "Read **bold**, *italic*, and `code` at [the site](https://example.com).", CGFloat(300)),
            ("paragraphs", "A paragraph long enough to wrap onto another line.\n\nA second paragraph.", 210),
            ("code", "```\nlet longLine = \"This line is wider than the view and can scroll sideways\"\n```", 300)
        ]
        for (name, markdown, width) in examples {
            let blocks = PluginViewMarkdown.parse(markdown)
            try checkAppearance("plugin-markdown/\(name)", width: width) {
                PluginMarkdownTextView(blocks: blocks)
            }
        }
    }

    func testFlowLayout() throws {
        let labels = ["Copy", "Insert", "Open", "Save", "Dismiss"].map { ActionLabel($0) }
        for spacing: CGFloat in [6, 10] {
            for (width, rows): (CGFloat, Int) in [(450, 1), (250, 2), (152, 3)] {
                try checkAppearance("plugin-flow/\(rows)-rows/spacing=\(Int(spacing))", width: width) {
                    let flow = HostFlowView(spacing: spacing)
                    for label in labels { flow.addArrangedSubview(label.native(prominent: false)) }
                    return flow
                }
            }
        }
    }

    @MainActor private struct ActionLabel {
        let title: String
        let target: String?
        let chip: String?

        init(_ title: String, target: String? = nil, chip: String? = nil) {
            self.title = title
            self.target = target
            self.chip = chip
        }

        var accessibilityName: String { target.map { "\(title) in \($0)" } ?? title }
        var tooltip: String { chip.map { "\(accessibilityName) (\($0))" } ?? accessibilityName }

        func native(prominent: Bool) -> PluginActionButton {
            let button = PluginActionButton(title: title, target: target, shortcutChip: chip, prominent: prominent) {}
            button.toolTip = tooltip
            button.setAccessibilityLabel(accessibilityName)
            button.setAccessibilityHelp(chip ?? "")
            return button
        }

    }
}


private final class PlainSearchField: NSTextField {
    override func accessibilityFrame() -> NSRect {
        // The SwiftUI plain style excludes the cell's 1-point alignment inset.
        super.accessibilityFrame().insetBy(dx: 1, dy: 1)
    }
}

private final class FieldBoxFixture: HostView {
    private let box: PluginFieldBoxView
    private let gutter: CGFloat = 5

    init(accent: PluginViewAccent?, focused: Bool) {
        box = PluginFieldBoxView(accent: accent, focused: focused)
        super.init()
        addSubview(box)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 220 + 2 * gutter, height: PluginUIStyle.fieldHeight + 2 * gutter)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        box.frame = bounds.insetBy(dx: gutter, dy: gutter)
    }
}
