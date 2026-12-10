import AppKit

final class AddRepositorySheetViewController: HostViewController, NSTextFieldDelegate {
    private let repositories: PluginRepositoryModel
    private let onClose: () -> Void
    private let input = RepositoryEntryField()
    private let error = HostLabel.librarySystem("", size: 10, color: .systemOrange)
    private let body = PluginLibraryStack()
    private lazy var add = GeneralSettingsButton(title: localized("Add Repository"), label: localized("Add Repository")) { [weak self] in
        self?.submit()
    }

    init(repositories: PluginRepositoryModel, onClose: @escaping () -> Void) {
        self.repositories = repositories
        self.onClose = onClose
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        view = body
        body.insets = NSEdgeInsets(top: 22, left: 22, bottom: 22, right: 22)
        body.alignment = .fill
        input.placeholderString = localized("GitHub repository (owner/name or URL)")
        input.delegate = self
        input.setAccessibilityLabel(input.placeholderString)
        input.isBezeled = true
        input.bezelStyle = .roundedBezel
        input.font = NSFont.systemFont(ofSize: 13)
        add.keyEquivalent = "\r"
        add.keyEquivalentModifierMask = []
        applyModelState()
    }

    var repositoryField: NSTextField { input }

    override func viewDidLoad() {
        super.viewDidLoad()
        observe(repositories)
    }

    override func applyModelState() {
        let title = HostLabel.librarySystem(localized("Add Repository"), size: 15, weight: .semibold)
        let detail = HostLabel.librarySystem(localized("Browse published Plugins from a public GitHub repository. Installing checks compatibility and any requested access."),
                                            size: 11, color: .secondaryLabelColor)
        let cancel = GeneralSettingsButton(title: localized("Cancel"), label: localized("Cancel"), action: onClose)
        cancel.keyEquivalent = "\u{1B}"
        cancel.keyEquivalentModifierMask = []
        let actions = PluginLibraryLine([NSView(), cancel, add], spacing: 8, flexible: 0)
        var views: [NSView] = [title, detail, input]
        if let message = repositories.repositoryError {
            error.attributedText = NSAttributedString(string: message, attributes: [.font: NSFont.systemFont(ofSize: 10)])
            views.append(error)
        }
        views.append(actions)
        body.setViews(views, spacing: 12)
        let size = NSSize(width: 440, height: body.measure(width: 440).height)
        preferredContentSize = size
        if let window = body.window { window.setContentSize(size) }
        else { body.frame.size = size }
        updateAddButton()
    }

    func controlTextDidChange(_ notification: Notification) { updateAddButton() }

    private func updateAddButton() {
        add.isEnabled = !input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() {
        if repositories.addRepository(input.stringValue) { onClose() }
    }
}


private final class RepositoryEntryField: NSTextField {
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
}
