import AppKit
import SpinnetCore

/// Asks before the whole Clipboard History goes, in its own window and in Settings.
final class ClipboardHistoryClearSheetViewController: NSViewController {
    private let confirmation: HostConfirmation
    private let respond: (HostConfirmationAnswer) -> Void

    init(count: Int, respond: @escaping (HostConfirmationAnswer) -> Void) {
        confirmation = Self.confirmation(count: count)
        self.respond = respond
        super.init(nibName: nil, bundle: nil)
        title = confirmation.localizedTitle
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    static func confirmation(count: Int) -> HostConfirmation {
        let seconds = Int(HostUndoPresenter.duration)
        return HostConfirmation(
            title: localized("Clear Clipboard History?"),
            message: count == 1
                ? localized("1 entry will be deleted. You can undo this for \(seconds) seconds.")
                : localized("All \(count) entries will be deleted. You can undo this for \(seconds) seconds."),
            confirmTitle: localized("Clear History"), isDestructive: true)
    }

    override func loadView() {
        let sheet = HostConfirmationSheetView(
            confirmation: confirmation, requester: nil, width: HostStyle.confirmationWidth(for: confirmation),
            maximumHeight: 240, embedded: false, hostName: localized("Clipboard History"), respond: respond)
        sheet.frame.size = sheet.fittingSize
        view = sheet
    }
}
