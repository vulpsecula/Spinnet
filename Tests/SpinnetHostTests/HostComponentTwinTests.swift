import AppKit
import XCTest
@testable import SpinnetHost

@MainActor
final class HostComponentTwinTests: XCTestCase {
    func testLabelStyles() throws {
        let styles: [(String, HostTextStyle)] = [
            ("windowTitle", HostStyle.TextStyle.windowTitle), ("body", HostStyle.TextStyle.body),
            ("bodyEmphasis", HostStyle.TextStyle.bodyEmphasis), ("secondary", HostStyle.TextStyle.secondary),
            ("sectionLabel", HostStyle.TextStyle.sectionLabel), ("mono", HostStyle.TextStyle.mono),
            ("sheetTitle", HostStyle.TextStyle.sheetTitle)
        ]
        for (name, baseStyle) in styles {
            for digits in [false, true] {
                var style = baseStyle
                style.monospacedDigit = digits
                for scale: CGFloat in [1, 1.5] {
                    let text = "Launch at Login 123"
                    try checkAppearance("label/\(name)/digits=\(digits)/scale=\(scale)", scale: scale) {
                        HostLabel(text, style: style)
                    }
                }
            }
        }
        try checkAppearance("label/secondary-color") {
            HostLabel("Secondary text", color: .secondaryLabelColor)
        }
        try checkAppearance("label/section") {
            HostLabel.sectionLabel("General settings")
        }
    }

    func testLabelLayout() throws {
        let text = "This is a sentence that wraps over several lines at a width of one hundred and sixty points."
        for spacing: CGFloat in [0, 2] {
            try checkAppearance("label/wrap/spacing=\(spacing)", width: 160) {
                let label = HostLabel(text)
                label.lineSpacing = spacing
                return label
            }
        }
        try checkAppearance("label/two-line-tail", width: 160) {
            let label = HostLabel(text)
            label.lineLimit = 2
            return label
        }
        try checkAppearance("label/middle", width: 160) {
            let label = HostLabel(text)
            label.lineLimit = 1
            label.truncationMode = .middle
            return label
        }
        try checkAppearance("label/minimum-scale", width: 74) {
            let label = HostLabel("Launch at Login")
            label.lineLimit = 1
            label.minimumScaleFactor = 0.6
            return label
        }
        try checkAppearance("label/centered", width: 160) {
            let label = HostLabel(text)
            label.alignment = .center
            return label
        }
        let title = HostTextStyle(size: 24, weight: .bold)
        try checkAppearance("label/tracking") {
            let label = HostLabel("Spinnet Settings", style: title)
            label.tracking = -0.48
            return label
        }
        try checkAppearance("label/runs") {
            let string = NSMutableAttributedString(string: "a", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .bold)])
            string.append(NSAttributedString(string: "b"))
            let label = HostLabel()
            label.attributedText = string
            return label
        }
    }

    func testIcon() throws {
        for weight: PhosphorIcon.Weight in [.regular, .bold, .fill] {
            for (size, icon): (CGFloat, PhosphorIcon) in [(12, .pushPin), (15, .x), (16, .checkCircle), (20, .gearSix)] {
                for secondary in [false, true] {
                    let icon = icon.weight(weight)
                    try checkAppearance("icon/\(weight)/\(size)/secondary=\(secondary)") {
                        HostIconView(icon, size: size, color: secondary ? .secondaryLabelColor : .labelColor)
                    }
                }
            }
        }
    }

    func testCircleButton() throws {
        for isOn in [false, true] {
            try checkAppearance("circle/on=\(isOn)") {
                let button = HostCircleButton(icon: .pushPin, label: "Pin", action: {})
                button.isOn = isOn
                return button
            }
        }
    }

    func testCapsuleButton() throws {
        let roles: [(String, HostCapsuleButton.Role)] = [
            ("quiet", .quiet), ("accent", .accent), ("destructive", .destructive)
        ]
        for (name, native) in roles {
            for height: CGFloat in [28, 32] {
                for fill in [false, true] {
                    for enabled in [false, true] {
                        try checkAppearance("capsule/\(name)/\(height)/fill=\(fill)/enabled=\(enabled)", width: fill ? 300 : nil) {
                            let button = HostCapsuleButton(title: "Clear History", role: native, height: height, fillsWidth: fill, action: {})
                            button.isEnabled = enabled
                            return button
                        }
                    }
                }
            }
        }
    }

    func testCard() throws {
        for padding: CGFloat in [16, 12] {
            try checkAppearance("card/padding=\(padding)", width: 240) {
                let card = HostCard(padding: padding)
                Self.embed(HostLabel("Launch at Login"), in: card.contentView, fillWidth: false)
                return card
            }
        }
    }

    func testToastChip() throws {
        for symbol: String? in ["checkmark.circle.fill", nil] {
            try checkAppearance("toast/symbol=\(symbol != nil)", margin: 24) {
                HostToastChip(text: "Copied", symbolName: symbol)
            }
        }
    }

    func testTitleBar() throws {
        let cases: [(String, String, String?, Bool?)] = [
            ("title", "Clipboard History", nil, nil),
            ("subtitle-pin-off", "Clipboard History", "Say hello", false),
            ("pin-on", "Emoji", nil, true),
            ("long", "Clipboard History Across Every Application and Desktop", nil, false)
        ]
        for (name, title, subtitle, pinned) in cases {
            try checkAppearance("title-bar/\(name)", width: 300) {
                let bar = HostTitleBar(title: title, closeLabel: "Close")
                bar.subtitle = subtitle
                bar.pin = pinned.map { .init(isPinned: $0, label: "Pin", help: "Toggle pin") }
                return bar
            }
        }
    }

    func testGlassContainer() throws {
        for glass: HostGlass in [.panel, .chip] {
            try checkAppearance("glass/\(glass)", width: 160, margin: 24) {
                let container = HostGlassContainer(glass: glass)
                let space = NSView()
                Self.embed(space, in: container.contentView, fillWidth: true)
                space.heightAnchor.constraint(equalToConstant: 60).isActive = true
                return container
            }
        }
    }
}
