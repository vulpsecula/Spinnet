import AppKit
import SwiftUI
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
                    try twin("label/\(name)/digits=\(digits)/scale=\(scale)", scale: scale) {
                        HostLabel(text, style: style)
                    } swiftUI: {
                        Text(text).hostFont(style)
                    }
                }
            }
        }
        try twin("label/secondary-color") {
            HostLabel("Secondary text", color: .secondaryLabelColor)
        } swiftUI: {
            Text("Secondary text").hostFont(HostStyle.TextStyle.body).foregroundStyle(.secondary)
        }
        try twin("label/section") {
            HostLabel.sectionLabel("General settings")
        } swiftUI: {
            Text("General settings").hostSectionLabel()
        }
    }

    func testLabelLayout() throws {
        let text = "This is a sentence that wraps over several lines at a width of one hundred and sixty points."
        for spacing: CGFloat in [0, 2] {
            try twin("label/wrap/spacing=\(spacing)", width: 160) {
                let label = HostLabel(text)
                label.lineSpacing = spacing
                return label
            } swiftUI: {
                Text(text).hostFont(HostStyle.TextStyle.body).lineSpacing(spacing)
            }
        }
        try twin("label/two-line-tail", width: 160) {
            let label = HostLabel(text)
            label.lineLimit = 2
            return label
        } swiftUI: {
            Text(text).hostFont(HostStyle.TextStyle.body).lineLimit(2)
        }
        try twin("label/middle", width: 160) {
            let label = HostLabel(text)
            label.lineLimit = 1
            label.truncationMode = .middle
            return label
        } swiftUI: {
            Text(text).hostFont(HostStyle.TextStyle.body).lineLimit(1).truncationMode(.middle)
        }
        try twin("label/minimum-scale", width: 74) {
            let label = HostLabel("Launch at Login")
            label.lineLimit = 1
            label.minimumScaleFactor = 0.6
            return label
        } swiftUI: {
            Text("Launch at Login").hostFont(HostStyle.TextStyle.body).lineLimit(1).minimumScaleFactor(0.6)
        }
        try twin("label/centered", width: 160) {
            let label = HostLabel(text)
            label.alignment = .center
            return label
        } swiftUI: {
            Text(text).hostFont(HostStyle.TextStyle.body).multilineTextAlignment(.center)
        }
        let title = HostTextStyle(size: 24, weight: .bold)
        try twin("label/tracking") {
            let label = HostLabel("Spinnet Settings", style: title)
            label.tracking = -0.48
            return label
        } swiftUI: {
            Text("Spinnet Settings").tracking(-0.48).hostFont(title)
        }
        try twin("label/runs") {
            let string = NSMutableAttributedString(string: "a", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .bold)])
            string.append(NSAttributedString(string: "b"))
            let label = HostLabel()
            label.attributedText = string
            return label
        } swiftUI: {
            (Text("a").bold() + Text("b")).hostFont(HostStyle.TextStyle.body)
        }
    }

    func testIcon() throws {
        for weight: PhosphorIcon.Weight in [.regular, .bold, .fill] {
            for (size, icon): (CGFloat, PhosphorIcon) in [(12, .pushPin), (15, .x), (16, .checkCircle), (20, .gearSix)] {
                for secondary in [false, true] {
                    let icon = icon.weight(weight)
                    try twin("icon/\(weight)/\(size)/secondary=\(secondary)") {
                        HostIconView(icon, size: size, color: secondary ? .secondaryLabelColor : .labelColor)
                    } swiftUI: {
                        Phosphor(icon, size: size)
                            .foregroundStyle(secondary ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.primary))
                    }
                }
            }
        }
    }

    func testCircleButton() throws {
        for isOn in [false, true] {
            try twin("circle/on=\(isOn)") {
                let button = HostCircleButton(icon: .pushPin, label: "Pin", action: {})
                button.isOn = isOn
                return button
            } swiftUI: {
                SwiftUIHostCircleButton(icon: .pushPin, label: "Pin", isOn: isOn, action: {})
            }
        }
    }

    func testCapsuleButton() throws {
        let roles: [(String, HostCapsuleButton.Role, HostCapsuleButtonStyle.Role)] = [
            ("quiet", .quiet, .quiet), ("accent", .accent, .accent), ("destructive", .destructive, .destructive)
        ]
        for (name, native, style) in roles {
            for height: CGFloat in [28, 32] {
                for fill in [false, true] {
                    for enabled in [false, true] {
                        try twin("capsule/\(name)/\(height)/fill=\(fill)/enabled=\(enabled)", width: fill ? 300 : nil) {
                            let button = HostCapsuleButton(title: "Clear History", role: native, height: height, fillsWidth: fill, action: {})
                            button.isEnabled = enabled
                            return button
                        } swiftUI: {
                            Button("Clear History") {}
                                .buttonStyle(HostCapsuleButtonStyle(role: style, height: height, fillsWidth: fill))
                                .disabled(!enabled)
                        }
                    }
                }
            }
        }
    }

    func testCard() throws {
        for padding: CGFloat in [16, 12] {
            try twin("card/padding=\(padding)", width: 240) {
                let card = HostCard(padding: padding)
                Self.embed(HostLabel("Launch at Login"), in: card.contentView, fillWidth: false)
                return card
            } swiftUI: {
                Text("Launch at Login").hostFont(HostStyle.TextStyle.body).hostCard(padding: padding)
            }
        }
    }

    func testToastChip() throws {
        for symbol: String? in ["checkmark.circle.fill", nil] {
            try twin("toast/symbol=\(symbol != nil)", margin: 24) {
                HostToastChip(text: "Copied", symbolName: symbol)
            } swiftUI: {
                SwiftUIHostToastChip(text: "Copied", systemImage: symbol)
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
            try twin("title-bar/\(name)", width: 300) {
                let bar = HostTitleBar(title: title, closeLabel: "Close")
                bar.subtitle = subtitle
                bar.pin = pinned.map { .init(isPinned: $0, label: "Pin", help: "Toggle pin") }
                return bar
            } swiftUI: {
                SwiftUIHostTitleBar(title: title, subtitle: subtitle, closeLabel: "Close", close: {},
                                    pin: pinned.map { .init(isPinned: $0, label: "Pin", help: "Toggle pin", toggle: {}) })
            }
        }
    }

    func testGlassContainer() throws {
        for glass: HostGlass in [.panel, .chip] {
            try twin("glass/\(glass)", width: 160, margin: 24) {
                let container = HostGlassContainer(glass: glass)
                let space = NSView()
                Self.embed(space, in: container.contentView, fillWidth: true)
                space.heightAnchor.constraint(equalToConstant: 60).isActive = true
                return container
            } swiftUI: {
                Color.clear.frame(height: 60).hostGlass(glass)
            }
        }
    }

    private func twin<Original: View>(_ name: String, width: CGFloat? = nil, scale: CGFloat = 1, margin: CGFloat = 8,
                                      appKit: () -> NSView, @ViewBuilder swiftUI: () -> Original) throws {
        let previousAppearance = NSApplication.shared.appearance
        defer { NSApp.appearance = previousAppearance }
        Self.enableAccessibility()

        var live: MountedView?
        for appearance: NSAppearance.Name in [.aqua, .darkAqua] {
            let mode = try XCTUnwrap(NSAppearance(named: appearance))
            NSApp.appearance = mode
            let nativeView = appKit()
            nativeView.updateHostEnvironment { $0.textScale = scale }
            let swiftView = NSHostingView(rootView: swiftUI().frame(width: width, alignment: .leading)
                .padding(margin)
                .background(Color(nsColor: Self.background(dark: mode.isDark)))
                .environment(\.hostTextScale, scale))
            let canvas = swiftView.fittingSize
            let reference = NSSize(width: canvas.width - 2 * margin, height: canvas.height - 2 * margin)
            let original = NSWindow(contentRect: NSRect(origin: .zero, size: canvas), styleMask: [.borderless],
                                    backing: .buffered, defer: false)
            original.isReleasedWhenClosed = false
            original.appearance = mode
            original.contentView = swiftView
            defer { original.close() }
            let candidate = MountedView(nativeView, appearance: mode, width: width, margin: margin)
            let measured = candidate.measure()
            let delta = NSSize(width: abs(reference.width - measured.width), height: abs(reference.height - measured.height))
            let id = "\(name)/\(appearance == .aqua ? "light" : "dark")"
            XCTAssertLessThanOrEqual(delta.width, 0.5, "\(id): \(reference) vs \(measured)")
            XCTAssertLessThanOrEqual(delta.height, 0.5, "\(id): \(reference) vs \(measured)")

            // Use equal bitmap dimensions so a sizing error does not mask a rendering error.
            swiftView.layoutSubtreeIfNeeded()
            candidate.layout(size: reference)
            let originalImage = try render(swiftView)
            let candidateImage = try render(candidate.root)
            let pixels = try BoardPixelDifference(originalImage, candidateImage)
            let metrics = String(format: "TWIN %@ Δ %.2f×%.2f pt, %.3f%% changed, largest %.0f pt\n",
                                 id, delta.width, delta.height, pixels.changedRatio * 100, pixels.largestRegion)
            FileHandle.standardOutput.write(Data(metrics.utf8))
            XCTAssertTrue(pixels.passes, id)
            let originalAX = accessibilityDump(of: swiftView)
            let candidateAX = accessibilityDump(of: candidate.root)
            let differences = BoardAccessibilityDifference.compare(originalAX, candidateAX)
            XCTAssertTrue(differences.isEmpty, "\(id): \(differences.joined(separator: "; "))")

            if !pixels.passes, let output = ProcessInfo.processInfo.environment["SPINNET_TWIN_ARTIFACT_DIR"] {
                let directory = URL(fileURLWithPath: output)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let stem = id.replacingOccurrences(of: "/", with: "-")
                for (kind, bitmap) in [("swiftui", originalImage), ("appkit", candidateImage)] {
                    try bitmap.representation(using: .png, properties: [:])?
                        .write(to: directory.appendingPathComponent("\(stem)-\(kind).png"))
                }
            }

            if let live {
                defer { live.window.close(); candidate.window.close() }
                live.window.appearance = mode
                live.layout(size: reference)
                let difference = try BoardPixelDifference(candidateImage, render(live.root))
                XCTAssertTrue(difference.passes, "\(name)/live-flip: \(difference.changedRatio), \(difference.largestRegion)")
            } else {
                live = candidate
            }
        }
    }

    private static func enableAccessibility() {
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }
    }

    private static func embed(_ view: NSView, in parent: NSView, fillWidth: Bool) {
        view.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            fillWidth ? view.trailingAnchor.constraint(equalTo: parent.trailingAnchor)
                : view.trailingAnchor.constraint(lessThanOrEqualTo: parent.trailingAnchor),
            view.topAnchor.constraint(equalTo: parent.topAnchor),
            view.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        ])
    }

    @MainActor private struct MountedView {
        let root = Backdrop()
        let holder = NSView()
        let window: NSWindow
        let view: NSView
        let margin: CGFloat

        init(_ view: NSView, appearance: NSAppearance, width: CGFloat? = nil, margin: CGFloat) {
            self.view = view
            self.margin = margin
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 240), styleMask: [.borderless],
                              backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = appearance
            window.contentView = root
            root.addSubview(view)
            if let width {
                view.removeFromSuperview()
                root.addSubview(holder)
                HostComponentTwinTests.embed(view, in: holder, fillWidth: true)
                holder.frame.size.width = width
                holder.widthAnchor.constraint(equalToConstant: width).isActive = true
            }
        }

        func measure() -> NSSize {
            guard holder.superview != nil else { return view.fittingSize }
            // The ancestor participates in the window's layout engine,
            // but no layout pass has assigned the label a frame yet.
            let content = window.contentView
            window.contentView = holder
            let size = holder.fittingSize
            window.contentView = content
            root.addSubview(holder)
            return size
        }

        func layout(size: NSSize) {
            window.setContentSize(NSSize(width: size.width + 2 * margin, height: size.height + 2 * margin))
            let frame = NSRect(origin: NSPoint(x: margin, y: margin), size: size)
            if holder.superview == nil { view.frame = frame } else { holder.frame = frame }
            root.needsDisplay = true
            root.layoutSubtreeIfNeeded()
        }
    }

    private static func background(dark: Bool) -> NSColor {
        HostStyle.rgb(dark ? 0x292B30 : 0xE5EAF4)
    }

    private final class Backdrop: NSView {
        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            HostComponentTwinTests.background(dark: effectiveAppearance.isDark).setFill()
            bounds.fill()
        }
    }
}
