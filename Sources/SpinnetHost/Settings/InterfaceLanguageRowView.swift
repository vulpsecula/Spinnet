import AppKit

/// The language picker and the instruction that follows a pending language change.
final class InterfaceLanguageRowView: HostView {
    private let language: InterfaceLanguageModel
    private let picker: SettingsCapsulePopUpButton
    private let note = HostLabel(color: .secondaryLabelColor)
    private let relaunch: GeneralSettingsButton
    private let stack = GeneralSettingsStack()
    private let relaunchRow = NSStackView()
    private var lastChoice: InterfaceLanguage?

    init(language: InterfaceLanguageModel) {
        self.language = language
        let options = InterfaceLanguage.allCases
        let label = InterfaceLanguageRow.accessibleNames(for: language)[0]
        picker = SettingsCapsulePopUpButton(label: label, titles: options.map(\.title),
                                           selectedIndex: options.firstIndex(of: language.choice) ?? 0) {
            language.choice = options[$0]
        }
        let buttonTitle = localized("Relaunch")
        relaunch = GeneralSettingsButton(title: buttonTitle, label: buttonTitle, size: .small, action: language.relaunch)
        super.init()
        picker.shownTitle = { InterfaceLanguageRow.selectedTitle(options[$0]) }
        let choiceRow = GeneralSettingsBalancedRow(title: label,
                                           detail: localized("Spinnet's own text. Plugins show their text as they provide it."),
                                           control: picker)
        picker.linkSettingsTitle(in: choiceRow.row)
        pinGeneralContent(stack)
        stack.addRow(choiceRow)

        relaunchRow.spacing = 12
        relaunchRow.alignment = .centerY
        let spacer = NSView()
        spacer.widthAnchor.constraint(greaterThanOrEqualToConstant: 12).isActive = true
        note.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        relaunch.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        for view in [note, spacer, relaunch] { relaunchRow.addArrangedSubview(view) }
        let noteGroup = GeneralSettingsStack(verticalInset: 0)
        noteGroup.addRow(relaunchRow)
        let bottom = NSView()
        bottom.heightAnchor.constraint(equalToConstant: 12).isActive = true
        noteGroup.addRow(bottom)
        stack.addRow(noteGroup)

        observe(language)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        guard language.choice != lastChoice else { return }
        lastChoice = language.choice
        picker.selectedIndex = InterfaceLanguage.allCases.firstIndex(of: language.choice) ?? 0
        stack.arrangedSubviews.last?.isHidden = !language.needsRelaunch
        relaunch.isHidden = !language.offersRelaunch
        relaunchRow.arrangedSubviews[1].isHidden = !language.offersRelaunch
        let message = language.offersRelaunch ? localized("Relaunch Spinnet to use the new language.") : InterfaceLanguageRow.quitNote
        note.attributedText = NSAttributedString(string: message, attributes: [.font: NSFont.systemFont(ofSize: 10)])
    }
}
