import AppKit
import SpinnetCore

enum SettingsPage: String, CaseIterable, Hashable {
    /// App-wide preferences. In a DEBUG Host its last section is Developer.
    case general
    case menu
    case appearance
    case privacyAndPermissions = "privacy-and-permissions"
    case about
}

struct ApplicationMetadata {
    let name: String
    let version: String
    let build: String
    let description: String
    let sourceURL: URL
    let licence: String
    let acknowledgements: String
    let copyright: String

    var versionAndBuild: String {
        localized("Version \(version) (Build \(build))")
    }

    static var current: ApplicationMetadata { ApplicationMetadata(
        name: "Spinnet",
        version: SpinnetReleaseLabel.current(),
        build: SpinnetReleaseLabel.build() ?? localized("Development"),
        description: localized("A mouse-first macOS action environment centered on a radial Menu."),
        sourceURL: URL(string: "https://github.com/vulpsecula/Spinnet")!,
        licence: "GPL-3.0-only", // Not localized: a licence identifier
        acknowledgements: localized("Built with Swift, AppKit and Sparkle."),
        copyright: "© 2026 Vulpsecula Software" // Not localized: a name
    ) }
}

private struct SettingsPageDescriptor {
    let title: String
    let showsEditorMode: Bool
    let accessibilityIdentifier: NSUserInterfaceItemIdentifier
}

extension SettingsPage {
    private var descriptor: SettingsPageDescriptor {
        switch self {
        case .general:
            return SettingsPageDescriptor(
                title: localized("General"),
                showsEditorMode: false,
                accessibilityIdentifier: NSUserInterfaceItemIdentifier("settings.page.general")
            )
        case .menu:
            return SettingsPageDescriptor(
                title: localized("Menu"),
                showsEditorMode: true,
                accessibilityIdentifier: NSUserInterfaceItemIdentifier("settings.page.menu")
            )
        case .appearance:
            return SettingsPageDescriptor(
                title: localized("Appearance"),
                showsEditorMode: true,
                accessibilityIdentifier: NSUserInterfaceItemIdentifier("settings.page.appearance")
            )
        case .privacyAndPermissions:
            return SettingsPageDescriptor(
                title: localized("Privacy & Permissions"),
                showsEditorMode: false,
                accessibilityIdentifier: NSUserInterfaceItemIdentifier("settings.page.privacy-and-permissions")
            )
        case .about:
            return SettingsPageDescriptor(
                title: localized("About"),
                showsEditorMode: false,
                accessibilityIdentifier: NSUserInterfaceItemIdentifier("settings.page.about")
            )
        }
    }

    var title: String { descriptor.title }

    /// The Menu page shows Spinnet's mark, the Status Item's drawing, in the
    /// sidebar (DESIGN.md); `lucideIcon` stands in if it cannot load.
    var showsSpinnetMark: Bool { self == .menu }

    /// The page's icon in the sidebar, as the Settings boards draw it.
    var lucideIcon: LucideIcon {
        switch self {
        case .general: return .settings
        case .menu: return .chartPie
        case .appearance: return .paintbrush
        case .privacyAndPermissions: return .hand
        case .about: return .info
        }
    }

    var systemImageName: String {
        switch self {
        case .general: return "gearshape"
        case .menu: return "circle.hexagongrid"
        case .appearance: return "paintbrush"
        case .privacyAndPermissions: return "hand.raised"
        case .about: return "info.circle"
        }
    }

    var showsEditorMode: Bool { descriptor.showsEditorMode }

    var accessibilityIdentifier: NSUserInterfaceItemIdentifier {
        descriptor.accessibilityIdentifier
    }
}
