import AppKit
import SpinnetCore

/// Asks before a Plugin is installed, or updated to a version that asks for
/// more access. Its rows are the Access part of the Plugin's own sheet, so
/// what is set here is found again there.
final class PluginReviewSheetViewController: HostViewController {
    /// One Plugin the sheet is about.
    private struct Subject {
        let manifest: PluginManifest
        let access: [PluginAccess]
        let icon: MenuItemIcon?
        /// "2.5.0 to 2.7.0", or the version and where it is from.
        let version: String
        var prerequisites: [PluginPrerequisite] = []
    }

    private let subjects: [Subject]
    private let isUpdate: Bool
    /// How many Plugins the button updates, with those that ask for nothing.
    private let count: Int
    private let appearance: MenuAppearanceModel?
    private let onCancel: () -> Void
    private let onConfirm: ([PluginID: Set<PluginCapability>]) -> Void
    /// The switches that are on.
    private(set) var allowed: [PluginID: Set<PluginCapability>]
    private(set) var lists: [PluginID: PluginAccessListView] = [:]
    private(set) lazy var cancel = HostCapsuleButton(title: isUpdate ? localized("Not Now") : localized("Cancel"), action: onCancel)
    private(set) lazy var confirm = HostCapsuleButton(title: confirmTitle, role: .accent) { [weak self] in
        guard let self else { return }
        onConfirm(allowed)
    }

    private init(_ subjects: [Subject], isUpdate: Bool, count: Int = 1, appearance: MenuAppearanceModel?,
                 onCancel: @escaping () -> Void, onConfirm: @escaping ([PluginID: Set<PluginCapability>]) -> Void) {
        self.subjects = subjects
        self.isUpdate = isUpdate
        self.count = count
        self.appearance = appearance
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        // Installing is asking for all of it. An update only gets what the
        // user turns on.
        allowed = Dictionary(uniqueKeysWithValues: subjects.map { ($0.manifest.id, isUpdate ? [] : Set($0.access.map(\.capability))) })
        super.init(nibName: nil, bundle: nil)
        if let appearance { observe(appearance) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// Before installing a package, or updating the installed Plugin with it.
    /// `onInstall` gets the access the user turned off.
    convenience init(installation: PendingPluginInstallation, appearance: MenuAppearanceModel? = nil,
                     onCancel: @escaping () -> Void, onInstall: @escaping (Set<PluginCapability>) -> Void) {
        let review = installation.review
        let manifest = review.manifest
        let asked = installation.installed.map(review.newAccess) ?? review.requestedAccess
        let version: String
        if let installed = installation.installed {
            version = localized("\(installed.version) to \(manifest.version)")
        } else if case .github(let source) = installation.installationSource {
            version = localized("\(manifest.version) from \(source.github)")
        } else {
            version = manifest.version
        }
        let subject = Subject(manifest: manifest, access: Self.access(asked, of: manifest),
                              icon: MenuItemIcon(manifest: manifest, packageRoot: installation.source), version: version,
                              prerequisites: installation.installed == nil ? review.unmetPrerequisites : [])
        self.init([subject], isUpdate: installation.installed != nil, appearance: appearance, onCancel: onCancel) { allowed in
            onInstall(Set(review.requestedAccess).subtracting(allowed[manifest.id] ?? []))
        }
    }

    /// Before applying updates of which some ask for more access.
    convenience init(confirmation: PluginUpdatesModel.Confirmation, appearance: MenuAppearanceModel? = nil,
                     onDecline: @escaping () -> Void, onUpdate: @escaping ([PluginID: Set<PluginCapability>]) -> Void) {
        let subjects = confirmation.items.filter { !$0.newAccess.isEmpty }.map { item in
            Subject(manifest: item.offer.manifest, access: Self.access(item.newAccess, of: item.offer.manifest),
                    icon: MenuItemIcon(manifest: item.offer.manifest, packageRoot: item.offer.packageURL),
                    version: localized("\(item.installedVersion) to \(item.offer.manifest.version)"))
        }
        self.init(subjects, isUpdate: true, count: confirmation.items.count, appearance: appearance,
                  onCancel: onDecline, onConfirm: onUpdate)
    }

    private static func access(_ asked: [PluginCapability], of manifest: PluginManifest) -> [PluginAccess] {
        PluginAccess.all(of: manifest).filter { asked.contains($0.capability) }
    }

    private var confirmTitle: String {
        guard isUpdate else { return localized("Install") }
        return count == 1 ? localized("Update") : localized("Update \(count) Plugins")
    }

    // MARK: Building

    override func loadView() {
        cancel.shortcut = .cancelAction
        confirm.shortcut = .defaultAction
        let content = PrivacyVerticalLayout()
        let header: SettingsSheetHeaderView
        var width = HostStyle.Settings.pluginSheetWidth
        if count == 1, let subject = subjects.first {
            let isCompact = PluginAccessListView.fitsCompactSheet(subject.access)
            if isCompact { width = SettingsSheetView.width }
            let name = subject.manifest.name
            header = SettingsSheetHeaderView(badge: SettingsSheetHeaderView.badge(subject.icon),
                                             title: isUpdate ? localized("Update \(name)?") : localized("Install \(name)?"),
                                             subtitle: subject.version)
            content.append(list(for: subject, isCompact: isCompact))
        } else {
            header = SettingsSheetHeaderView(title: localized("Review Plugin Updates"), subtitle: summary)
            for (index, subject) in subjects.enumerated() {
                content.append(PluginReviewLabelView(icon: subject.icon, name: subject.manifest.name, version: subject.version),
                               top: index == 0 ? 0 : HostStyle.Settings.Space.s5, bottom: HostStyle.Settings.Space.s2)
                content.append(list(for: subject, isGrouped: true))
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

    private var summary: String {
        if subjects.count == count { return localized("\(count) updates ask for more access") }
        return subjects.count == 1 ? localized("1 of \(count) updates asks for more access")
            : localized("\(subjects.count) of \(count) updates ask for more access")
    }

    private func list(for subject: Subject, isCompact: Bool = false, isGrouped: Bool = false) -> PluginAccessListView {
        let id = subject.manifest.id
        let list = PluginAccessListView(
            pluginName: subject.manifest.name, access: subject.access, state: state(of: subject), beforeInstall: true,
            isCompact: isCompact, showsBadges: isCompact, isGrouped: isGrouped,
            leadingRows: { Self.rows(for: subject, badges: isCompact, leading: $0) }
        ) { [weak self] capability, on in
            guard let self else { return }
            if on { allowed[id, default: []].insert(capability) } else { allowed[id]?.remove(capability) }
            lists[id]?.update(access: subject.access, state: state(of: subject))
        }
        lists[id] = list
        return list
    }

    private func state(of subject: Subject) -> PluginAccessListView.State {
        let isAlone = isUpdate && count == 1
        return .init(on: allowed[subject.manifest.id] ?? [],
                     fresh: isAlone ? Dictionary(uniqueKeysWithValues: subject.access.map { ($0.capability, subject.manifest.version) }) : [:])
    }

    // MARK: What is missing on this Mac

    private static func rows(for subject: Subject, badges: Bool, leading: CGFloat) -> [NSView] {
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
                badge = SettingsGlyphBadgeView(.gearFine)
            }
            let row = SettingsControlRow(badge: badges ? badge : nil, title: title, leading: leading)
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
