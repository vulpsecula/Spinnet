import AppKit
import SpinnetCore

/// The Marketplace's installation review, presented within the AppKit panel.
final class MarketplaceInstallSheetViewController: HostViewController {
    private let installation: PendingPluginInstallation
    private let onCancel: () -> Void
    private let onInstall: () -> Void

    init(installation: PendingPluginInstallation, onCancel: @escaping () -> Void, onInstall: @escaping () -> Void) {
        self.installation = installation
        self.onCancel = onCancel
        self.onInstall = onInstall
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        let review = installation.review
        let manifest = review.manifest
        let heading = HostLabel.librarySystem(localized("Install \(manifest.name)?"), size: 17, weight: .semibold)
        var headings: [NSView] = [heading]
        var footer: [NSView] = []
        if !review.requestedAccess.isEmpty {
            headings.append(HostLabel.librarySystem(localized("Installing allows \(manifest.name) to use:"), size: 11))
            let requested = PluginLibraryStack()
            requested.setViews(review.requestedAccess.map {
                PluginUpdateReviewRowView.symbolLabel($0.localizedTitle, symbol: "checkmark.shield", size: 13)
            }, spacing: 4)
            headings.append(requested)
            footer.append(HostLabel.librarySystem(localized("You can revoke access later in Plugin Settings."),
                                                  size: 10, color: .secondaryLabelColor))
        }
        let disclosure = PluginPermissionDisclosure(manifest: manifest)
        let groups = PluginConsentGroup.allCases.map { group in
            let row = PluginLibraryStack()
            row.setViews([HostLabel.librarySystem(group.localizedTitle, size: 11, weight: .semibold),
                          HostLabel.librarySystem(disclosure.details(for: group, appName: NativeAppScripts.installedName, scriptingDisclosure: { name in localized("\(name): anything \(name) lets scripts do, such as reading and changing its content") }), size: 10, color: .secondaryLabelColor)], spacing: HostStyle.Settings.subtitleGap)
            return row
        }
        let access = PluginLibraryStack()
        access.insets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        access.setViews([HostLabel.librarySystem("\(manifest.name) · \(manifest.version)", size: 13, weight: .bold)] + groups, spacing: 12)
        access.layer?.cornerRadius = 12
        access.layer?.cornerCurve = .continuous
        access.layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.03).cgColor
        var details: [NSView] = []
        if !review.unmetPrerequisites.isEmpty {
            details.append(HostLabel.librarySystem(localized("You can still install this Plugin."), size: 11, weight: .semibold))
            details += review.unmetPrerequisites.map {
                PluginUpdateReviewRowView.symbolLabel($0.localizedInstallationNote, symbol: "exclamationmark.circle",
                                                      size: 12, color: .secondaryLabelColor)
            }
        }
        let scroll = PluginLibraryScrollView(hostScroller: false)
        scroll.list.setViews(details + [access], spacing: 12)
        let cancel = PluginSheetButton(title: localized("Cancel"), label: localized("Cancel"), action: onCancel)
        let install = PluginSheetButton(title: localized("Install"), label: localized("Install"), action: onInstall)
        cancel.keyEquivalent = "\u{1B}"
        install.keyEquivalent = "\r"
        cancel.keyEquivalentModifierMask = []
        install.keyEquivalentModifierMask = []
        let actions = PluginLibraryLine([cancel, NSView(), install], spacing: 8, flexible: 1)
        let size = NSSize(width: 600, height: 560)
        view = PluginLibraryReviewSheetLayout(size: size, heading: headings, scroll: scroll, footer: footer, actions: actions)
        preferredContentSize = size
    }
}
