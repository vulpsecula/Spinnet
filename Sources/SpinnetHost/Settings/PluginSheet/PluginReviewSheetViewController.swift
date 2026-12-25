import AppKit
import SpinnetCore

/// Lists what Plugins ask for and asks once for all of it: before they are
/// installed or updated, or before an installed one may run.
final class PluginReviewSheetViewController: HostViewController {
    private enum Question { case install, update, allow }

    /// One Plugin the sheet is about.
    private struct Subject {
        let manifest: PluginManifest
        let access: [PluginAccess]
        let icon: MenuItemIcon?
        /// "2.5.0 to 2.7.0", or the version and where it is from.
        let version: String
        var prerequisites: [PluginPrerequisite] = []

        var asksForNothing: Bool { access.isEmpty && prerequisites.isEmpty }
        /// Where its most serious access stands among all, the first of its list.
        var rank: Int {
            access.first.flatMap { PluginCapability.allCases.firstIndex(of: $0.capability) } ?? PluginCapability.allCases.count
        }
    }

    private let question: Question
    private let subjects: [Subject]
    /// How many Plugins the button installs or updates, with those that ask
    /// for nothing.
    private let count: Int
    private let appearance: MenuAppearanceModel?
    private let onCancel: () -> Void
    private let onConfirm: () -> Void
    private(set) var lists: [PluginID: PluginAccessListView] = [:]
    private(set) lazy var cancel = HostCapsuleButton(title: question == .install ? localized("Cancel") : localized("Not Now"), action: onCancel)
    private(set) lazy var confirm = HostCapsuleButton(title: confirmTitle, role: .accent, action: onConfirm)

    private init(_ question: Question, _ subjects: [Subject], count: Int = 1, appearance: MenuAppearanceModel?,
                 onCancel: @escaping () -> Void, onConfirm: @escaping () -> Void) {
        self.question = question
        // A long sheet scrolls, so what matters most comes first here too.
        self.subjects = subjects.sorted { $0.rank < $1.rank }
        self.count = count
        self.appearance = appearance
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        super.init(nibName: nil, bundle: nil)
        if let appearance { observe(appearance) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// Before installing packages, or updating an installed Plugin with one.
    convenience init(installations: [PendingPluginInstallation], appearance: MenuAppearanceModel? = nil,
                     onCancel: @escaping () -> Void, onInstall: @escaping () -> Void) {
        let updates = installations.count == 1 && installations[0].installed != nil
        self.init(updates ? .update : .install, installations.map { installation in
            let manifest = installation.review.manifest
            let version: String
            if let installed = installation.installed {
                version = localized("\(installed.version) to \(manifest.version)")
            } else if case .github(let source) = installation.installationSource {
                version = localized("\(manifest.version) from \(source.github)")
            } else {
                version = manifest.version
            }
            return Subject(manifest: manifest, access: Self.access(asked: installation.review),
                           icon: MenuItemIcon(manifest: manifest, packageRoot: installation.source), version: version,
                           prerequisites: installation.installed == nil ? installation.review.unmetPrerequisites : [])
        }, count: installations.count, appearance: appearance, onCancel: onCancel, onConfirm: onInstall)
    }

    /// Before applying updates of which some ask for more access.
    convenience init(confirmation: PluginUpdatesModel.Confirmation, appearance: MenuAppearanceModel? = nil,
                     onDecline: @escaping () -> Void, onUpdate: @escaping () -> Void) {
        let subjects = confirmation.items.filter { !$0.newAccess.isEmpty }.map { item in
            Subject(manifest: item.offer.manifest, access: Self.access(asked: item.offer.review),
                    icon: MenuItemIcon(manifest: item.offer.manifest, packageRoot: item.offer.packageURL),
                    version: localized("\(item.installed.version) to \(item.offer.manifest.version)"))
        }
        self.init(.update, subjects, count: confirmation.items.count, appearance: appearance,
                  onCancel: onDecline, onConfirm: onUpdate)
    }

    /// Before an installed Plugin may run whose access the user has not
    /// agreed to, or not to all of it. `addedHosts` are the user's own.
    convenience init(allowing missing: [PluginCapability], of manifest: PluginManifest, addedHosts: [String], icon: MenuItemIcon?,
                     appearance: MenuAppearanceModel? = nil, onCancel: @escaping () -> Void, onAllow: @escaping () -> Void) {
        let access = Self.access(asked: .init(manifest: manifest, requestedAccess: missing, addedHTTPSHosts: addedHosts))
        self.init(.allow, [Subject(manifest: manifest, access: access, icon: icon, version: manifest.version)],
                  appearance: appearance, onCancel: onCancel, onConfirm: onAllow)
    }

    private static func access(asked review: PluginInstallationReview) -> [PluginAccess] {
        PluginAccess.all(of: review.manifest, addedHosts: review.addedHTTPSHosts)
            .filter { review.requestedAccess.contains($0.capability) }
    }

    private var confirmTitle: String {
        switch question {
        case .install: localized("Install")
        case .update: count == 1 ? localized("Update") : localized("Update \(count) Plugins")
        case .allow: localized("Allow")
        }
    }

    // MARK: Building

    override func loadView() {
        cancel.shortcut = .cancelAction
        confirm.shortcut = .defaultAction
        let content = PrivacyVerticalLayout()
        let header: SettingsSheetHeaderView
        var width = HostStyle.Settings.pluginSheetWidth
        if count == 1, let subject = subjects.first {
            if PluginAccessListView.fitsCompactSheet(subject.access) { width = SettingsSheetView.width }
            header = SettingsSheetHeaderView(badge: SettingsSheetHeaderView.badge(subject.icon), title: title(for: subject.manifest.name),
                                             subtitle: question == .allow ? localized("Its Actions are unavailable until you do") : subject.version)
            content.append(list(for: subject))
        } else {
            header = SettingsSheetHeaderView(title: question == .install ? localized("Install \(count) Plugins?") : localized("Review Plugin Updates"),
                                             subtitle: question == .install ? nil : summary)
            for (index, subject) in subjects.filter({ !$0.asksForNothing }).enumerated() {
                content.append(PluginReviewLabelView(icon: subject.icon, name: subject.manifest.name, version: subject.version),
                               top: index == 0 ? 0 : HostStyle.Settings.Space.s5, bottom: HostStyle.Settings.Space.s2)
                content.append(list(for: subject))
            }
            let others = subjects.filter(\.asksForNothing).map(\.manifest.name)
            if !others.isEmpty {
                let row = SettingsControlRow(title: MenuEditorModel.listed(others),
                                             detail: others.count == 1 ? localized("Asks for no access") : localized("Ask for no access"))
                content.append(PluginAccessListView.card([row]), top: HostStyle.Settings.Space.s5)
            }
        }
        let sheet = SettingsSheetView(width: width, header: header, content: content,
                                      foot: SettingsSheetFootView(buttons: [cancel, confirm]))
        sheet.setAccessibilityElement(true)
        sheet.setAccessibilityRole(.group)
        sheet.setAccessibilityLabel(header.title.text)
        view = sheet
        applyModelState()
    }

    private func title(for name: String) -> String {
        switch question {
        case .install: localized("Install \(name)?")
        case .update: localized("Update \(name)?")
        case .allow: localized("Allow \(name)?")
        }
    }

    private var summary: String {
        if subjects.count == count { return localized("\(count) updates ask for more access") }
        return subjects.count == 1 ? localized("1 of \(count) updates asks for more access")
            : localized("\(subjects.count) of \(count) updates ask for more access")
    }

    private func list(for subject: Subject) -> PluginAccessListView {
        let missing = Self.rows(for: subject, leading: subject.access.isEmpty ? HostStyle.Settings.Space.s4 : PluginAccessListView.leading)
        let list = PluginAccessListView(subject.access, before: missing, showsHosts: true)
        lists[subject.manifest.id] = list
        return list
    }

    // MARK: What is missing on this Mac

    private static func rows(for subject: Subject, leading: CGFloat) -> [NSView] {
        subject.prerequisites.map { missing in
            let title: String
            let problem: String
            let badge: NSView
            let commands = neededBy(missing, of: subject.manifest)
            switch missing.kind {
            case .externalApp(_, let name):
                title = name
                problem = localized("Not on this Mac, needed by \(commands)")
                // A Plugin named after its App carries that App's icon.
                badge = name == subject.manifest.name
                    ? PluginBadgeView(side: HostStyle.Settings.badgeSize, icon: subject.icon) : SettingsGlyphBadgeView(.appWindow)
            case .systemPermission(let permission):
                title = permission.localizedTitle
                problem = localized("Off in System Settings, needed by \(commands)")
                badge = SettingsGlyphBadgeView(PermissionTile(permission: permission).icon)
            case .hostComponent(.backgroundOperations):
                title = localized("Background Operations")
                problem = localized("Off in Privacy & Permissions, needed by \(commands)")
                badge = SettingsGlyphBadgeView(.settings)
            }
            let row = SettingsControlRow(badge: badge, title: title, leading: leading)
            row.update(detail: problem, dot: HostStyle.Status.needsAttention)
            return row
        }
    }

    private static func neededBy(_ missing: PluginPrerequisite, of manifest: PluginManifest) -> String {
        let commands = manifest.commands.filter { missing.commandIDs.contains($0.id) }
        guard commands.count > 1, commands.count == manifest.commands.count else {
            return MenuEditorModel.listed(commands.map(\.title))
        }
        return commands.count == 2 ? localized("both Commands") : localized("every Command")
    }

    override func applyModelState() {
        if let appearance { view.updateHostEnvironment { $0.textScale = CGFloat(appearance.textScale) } }
    }
}

/// Above one Plugin's rows in a sheet about several: which, and from which
/// version to which.
private final class PluginReviewLabelView: PrivacyLayoutView {
    private let badge: PluginBadgeView
    private let name: HostLabel
    private let version: HostLabel

    init(icon: MenuItemIcon?, name: String, version: String) {
        badge = PluginBadgeView(side: HostStyle.Settings.badgeSize, icon: icon)
        self.name = HostLabel(name, style: HostStyle.Settings.Font.bodyStrong)
        self.version = HostLabel(version, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        super.init()
        self.name.accessibilityKind = .heading
        for view in [badge, self.name, self.version] { addSubview(view) }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let height = HostStyle.Settings.Control.sm
        let gap = HostStyle.Settings.Space.s2
        var x = HostStyle.Settings.Space.s1
        let side = badge.side
        place(badge, x: x, y: (height - side) / 2, width: side, height: side, placing: placing)
        x += side + gap
        let limit = width - HostStyle.Settings.Space.s1
        for label in [name, version] {
            let size = label.size(forWidth: max(1, limit - x))
            place(label, x: x, y: (height - size.height) / 2, width: size.width, height: size.height, placing: placing)
            x += size.width + gap
        }
        return height
    }
}
