import AppKit

/// Names a public GitHub repository to browse Plugins from.
final class AddRepositorySheetViewController: HostViewController {
    private let repositories: PluginRepositoryModel
    private let onClose: () -> Void
    private lazy var input = ConfigurationTextFieldView(text: "", placeholder: localized("GitHub repository (owner/name or URL)")) { [weak self] _ in
        self?.updateAddButton()
    }
    private let error = PluginStatusLineView("", color: HostStyle.Status.failed)
    private let content = PrivacyVerticalLayout()
    private lazy var add = HostCapsuleButton(title: localized("Add Repository"), role: .accent) { [weak self] in self?.submit() }

    init(repositories: PluginRepositoryModel, onClose: @escaping () -> Void) {
        self.repositories = repositories
        self.onClose = onClose
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        let title = localized("Add Repository")
        input.setAccessibilityLabel(input.placeholderString)
        content.append(input)
        content.append(error, top: HostStyle.Settings.Space.s2)
        let cancel = HostCapsuleButton(title: localized("Cancel"), action: onClose)
        cancel.shortcut = .cancelAction
        add.shortcut = .defaultAction
        view = SettingsSheetView(header: SettingsSheetHeaderView(title: title), content: content,
                                 foot: SettingsSheetFootView(buttons: [cancel, add]))
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.group)
        view.setAccessibilityLabel(title)
        applyModelState()
    }

    var repositoryField: NSTextField { input }

    override func viewDidLoad() {
        super.viewDidLoad()
        observe(repositories)
    }

    override func applyModelState() {
        error.text = repositories.repositoryError ?? ""
        error.isHidden = repositories.repositoryError == nil
        content.invalidatePrivacyLayout()
        updateAddButton()
    }

    private func updateAddButton() {
        add.isEnabled = !input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() {
        if repositories.addRepository(input.stringValue) { onClose() }
    }
}
