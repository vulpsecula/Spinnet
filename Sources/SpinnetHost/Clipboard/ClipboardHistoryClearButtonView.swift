import AppKit
import SpinnetCore

final class ClipboardHistoryClearButtonView: PrivacyFooterLink {
    init(action: @escaping () -> Void) {
        super.init(localized("Clear History…"), destructive: true, action: {})
        onPress = { [weak self] in
            guard let window = self?.window else { return }
            ClipboardHistoryClearConfirmation.present(over: window, clear: action)
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}

@MainActor enum ClipboardHistoryClearConfirmation {
    static func present(over window: NSWindow, clear: @escaping () -> Void) {
        guard window.attachedSheet == nil else { return }
        let confirmation = HostConfirmation(title: localized("Delete all retained clipboard entries?"),
            message: localized("This cannot be undone. Collection and Plugin grants do not change."),
            confirmTitle: localized("Clear History"), isDestructive: true)
        let panel = ConfirmationNSPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        var answered = false
        let respond: (HostConfirmationAnswer) -> Void = { [weak window, weak panel] answer in
            guard !answered, let window, let panel else { return }
            answered = true
            if window.attachedSheet === panel { window.endSheet(panel) }
            panel.orderOut(nil)
            if answer == .confirmed { clear() }
        }
        let sheet = HostConfirmationSheetView(confirmation: confirmation, requester: nil,
            width: HostStyle.confirmationWidth, maximumHeight: 240, embedded: false,
            hostName: localized("Clipboard History"), cancelShortcut: .cancelAction, respond: respond)
        panel.contentView = HostConfirmationPanelContentView(sheet: sheet)
        panel.setContentSize(sheet.fittingSize)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.isReleasedWhenClosed = false
        panel.setAccessibilityLabel(confirmation.localizedTitle)
        panel.onCancel = { respond(.declined) }
        window.beginSheet(panel)
    }
}
