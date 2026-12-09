import AppKit

final class ClipboardHistoryClearButtonView: PrivacyPlainButton {
    private let presenter = HostAlertPresenter()

    init(action: @escaping () -> Void) {
        super.init(title: localized("Clear History…"), style: HostTextStyle(size: 13, weight: .semibold),
                   color: HostStyle.Chrome.refused)
        onPress = { [weak self] in
            guard let self, let window = self.window, window.attachedSheet == nil else { return }
            let content = HostAlertContent(
                title: localized("Delete all retained clipboard entries?"),
                message: localized("This cannot be undone. Collection and Plugin grants do not change."),
                buttons: [
                    .init(title: localized("Clear History"), role: .destructive, id: "clear"),
                    .init(title: localized("Cancel"), role: .cancel, id: "cancel")
                ])
            self.presenter.update(nil, over: window) { _ in }
            self.presenter.update(content, over: window) { [weak self] id in
                self?.presenter.update(nil, over: self?.window) { _ in }
                if id == "clear" { action() }
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}
