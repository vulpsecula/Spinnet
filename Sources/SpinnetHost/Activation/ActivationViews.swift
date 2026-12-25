import AppKit
import SpinnetCore
import SpinnetWindowing

extension ActivationModel {
    /// Asks a visible Activation card to focus its code field.
    static let focusCodeField = Notification.Name("com.vulpsecula.Spinnet.activation.focus-code") // Not localized: a notification name
}

/// The reminder an Official Build shows at launch after its Trial, at most
/// once a day. It never blocks: every choice, or closing it, dismisses it.
final class ActivationReminderWindowController: NSWindowController {
    private let activation: ActivationModel
    private let enterCode: () -> Void
    private let openURL: (URL) -> Bool

    init(activation: ActivationModel, enterCode: @escaping () -> Void,
         openURL: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.activation = activation
        self.enterCode = enterCode
        self.openURL = openURL
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 180),
                                styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Spinnet" // Not localized: the app name
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.auxiliary)
        super.init(window: window)
        let content = ActivationReminderContent(
            purchaseURL: activation.purchaseURL,
            buy: { [weak self] url in self?.finish { _ = openURL(url) } },
            enterCode: { [weak self] in self?.finish(enterCode) },
            later: { [weak self] in self?.finish {} }
        )
        window.contentView = content
        let size = content.fittingSize
        window.contentMinSize = size
        window.setContentSize(size)
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("ActivationReminderWindowController is not decoded from a nib")
    }

    /// Shows the reminder if one is due and records it.
    @discardableResult
    func presentIfDue() -> Bool {
        guard activation.isReminderDue else { return false }
        activation.recordReminderShown()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        HostScreenPresence.activateSpinnet()
        return true
    }

    private func finish(_ then: () -> Void) {
        close()
        then()
    }
}

final class ActivationReminderContent: HostView {
    private let heading = HostLabel(localized("Your Spinnet Trial has ended"),
                                    style: HostStyle.TextStyle.sheetTitle)
    private let explanation = HostLabel(
        localized("Every feature keeps working. If Spinnet is useful to you, an Activation Code supports its development and removes this reminder."))
    private let laterButton: HostCapsuleButton
    private let codeButton: HostCapsuleButton
    private let buyButton: HostCapsuleButton?

    private let width: CGFloat = 420
    private let inset: CGFloat = 20
    private let textGap = HostStyle.Settings.Space.s2
    private let buttonGap = HostStyle.Settings.Space.s5
    private let buttonSpacing = HostStyle.Settings.Space.s2

    init(purchaseURL: URL?, buy: @escaping (URL) -> Void, enterCode: @escaping () -> Void,
         later: @escaping () -> Void) {
        laterButton = HostCapsuleButton(title: localized("Later"), action: later)
        codeButton = HostCapsuleButton(title: localized("Enter Activation Code"), action: enterCode)
        buyButton = purchaseURL.map { url in
            HostCapsuleButton(title: localized("Buy Spinnet"), role: .accent) { buy(url) }
        }
        super.init()
        laterButton.shortcut = .cancelAction
        buyButton?.shortcut = .defaultAction
        heading.accessibilityKind = .heading
        for label in [heading, explanation] {
            label.updateHostEnvironment { $0.textScale = 1 }
            addSubview(label)
        }
        for button in buttons { addSubview(button) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var buttons: [HostCapsuleButton] { [laterButton, codeButton] + [buyButton].compactMap { $0 } }
    private var contentWidth: CGFloat { width - 2 * inset }
    private var buttonHeight: CGFloat { buttons.map(\.intrinsicContentSize.height).max() ?? 0 }

    override var fittingSize: NSSize {
        NSSize(width: width, height: 2 * inset + textGap + buttonGap + buttonHeight
               + heading.size(forWidth: contentWidth).height + explanation.size(forWidth: contentWidth).height)
    }

    override func layout() {
        super.layout()
        var y = inset
        for (label, gap) in [(heading, textGap), (explanation, buttonGap)] {
            let size = label.size(forWidth: contentWidth)
            label.frame = NSRect(x: inset, y: pixelRounded(y), width: contentWidth, height: size.height)
            y += size.height + gap
        }
        var trailing = width - inset
        for button in buttons.reversed() {
            let size = button.intrinsicContentSize
            button.frame = NSRect(x: pixelRounded(trailing - size.width), y: pixelRounded(y),
                                  width: size.width, height: size.height)
            trailing -= size.width + buttonSpacing
        }
    }
}
