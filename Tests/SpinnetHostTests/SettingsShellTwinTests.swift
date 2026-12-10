import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class SettingsShellTwinTests: XCTestCase {
    private let scales: [CGFloat] = [1, 1.5]

    func testNavigationButtons() throws {
        for scale in scales {
            for page in [SettingsPage.about, .privacyAndPermissions] {
                for selected in [false, true] {
                    try checkAppearance("navigation/\(page.rawValue)/selected=\(selected)/\(scale)", width: 184, scale: scale) {
                        SettingsNavigationButton(page: page, isSelected: selected, onSelect: {})
                    }
                }
            }
        }
    }

    func testTriggerStatusBar() throws {
        for scale in scales {
            for (name, granted, enabled, allTriggers) in [
                ("mouse", true, true, false),
                ("all", true, true, true),
                ("attention", false, true, false),
                ("off", true, false, false)
            ] {
                let suite = "settings-shell-twins.\(UUID())"
                let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
                defer { defaults.removePersistentDomain(forName: suite) }
                let trigger = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] },
                                               trackpadConflictCheck: { _ in [] })
                trigger.isEnabled = enabled
                if allTriggers {
                    trigger.keyboardShortcut = MenuKeyboardShortcut(manualText: "⌥M")
                    trigger.trackpadTrigger = .threeFingers
                }
                let privacy = PrivacyPermissionsModel(grantStore: PluginCapabilityGrantStore(), manifests: { [] },
                    accessibilityPermissionCheck: { granted }, defaults: defaults, screenRecordingPermissionCheck: { false },
                    backgroundOperationsCheck: { .notEnabled })
                try checkAppearance("status/\(name)/\(scale)", width: 204, scale: scale) {
                    SettingsTriggerStatusBarView(trigger: trigger, privacy: privacy, onToggle: {})
                }
            }
        }
    }

    func testTrackpadGlyph() throws {
        for scale in scales {
            for size: CGFloat in [15, 22] {
                try checkAppearance("trackpad/\(size)/\(scale)", scale: scale) {
                    let glyph = TrackpadFingersGlyphView()
                    return TrackpadGlyphTwinView(glyph: glyph, size: size)
                }
            }
        }
    }

    func testPermissionGuideBanner() throws {
        for scale in scales {
            try checkAppearance("permission-banner/\(scale)", scale: scale) {
                PermissionGuideBannerView(openSettings: {}, dismiss: {})
            }
        }
    }
}

private final class TrackpadGlyphTwinView: NSView {
    private let size: CGFloat

    init(glyph: TrackpadFingersGlyphView, size: CGFloat) {
        self.size = size
        super.init(frame: .zero)
        addSubview(glyph)
        glyph.autoresizingMask = [.width, .height]
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: size, height: size) }

    override func layout() {
        super.layout()
        subviews.first?.frame = bounds
    }
}
