import AppKit
import SpinnetWindowing

@MainActor final class HostSheetPresenter {
    private let onUserDismiss: () -> Void
    private let onDidDismiss: () -> Void
    private var sheet: HostSheetWindow?
    private var hasPresented = false

    /// onUserDismiss runs when the user closes the sheet (Esc, or a button
    /// inside calling dismissFromSheet()); onDidDismiss runs after any close.
    init(onUserDismiss: @escaping () -> Void = {}, onDidDismiss: @escaping () -> Void = {}) {
        self.onUserDismiss = onUserDismiss
        self.onDidDismiss = onDidDismiss
    }

    var isPresented: Bool { sheet != nil }

    /// Presents make()'s controller as a sheet on parent's window when
    /// isPresented turns true (make runs once per presentation) and closes
    /// it, without onUserDismiss, when it turns false.
    func update(isPresented: Bool, over parent: NSViewController, make: () -> NSViewController) {
        guard isPresented else {
            hasPresented = false
            endSheet(returnCode: .abort)
            return
        }
        guard !hasPresented, let window = parent.view.window else { return }

        let sheet = HostSheetWindow(contentViewController: make())
        sheet.onCancel = { [weak self] in self?.dismissFromSheet() }
        hasPresented = true
        self.sheet = sheet
        window.beginSheet(sheet) { [weak self, weak sheet] response in
            guard let self else { return }
            if self.sheet === sheet { self.sheet = nil }
            if response == .cancel { self.onUserDismiss() }
            self.onDidDismiss()
        }
    }

    /// For the sheet's own Cancel/Done buttons: closes it as the user would.
    func dismissFromSheet() {
        endSheet(returnCode: .cancel)
    }

    private func endSheet(returnCode: NSApplication.ModalResponse) {
        guard let sheet, let parent = sheet.sheetParent else { return }
        self.sheet = nil
        parent.endSheet(sheet, returnCode: returnCode)
    }
}

private final class HostSheetWindow: HostWindow {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    /// Esc closes the sheet wherever focus is, except while an input method
    /// is composing text: then Esc belongs to the composition.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           event.charactersIgnoringModifiers == "\u{1B}",
           event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
           (firstResponder as? NSTextInputClient)?.hasMarkedText() != true {
            if !event.isARepeat { cancelOperation(nil) }
            return
        }
        super.sendEvent(event)
    }

    override func performClose(_ sender: Any?) {
        cancelOperation(sender)
    }
}

struct HostAlertContent: Equatable {
    var title: String
    var message: String
    var buttons: [Button]

    struct Button: Equatable {
        enum Role { case plain, cancel, destructive }
        var title: String
        var role: Role = .plain
        /// Return chooses it (SwiftUI's .keyboardShortcut(.defaultAction)).
        var isDefault = false
        var id: String               // for Equatable; actions are separate
    }
}

@MainActor final class HostAlertPresenter {
    private var content: HostAlertContent?
    private var alert: NSAlert?
    private var action: ((String) -> Void)?

    /// Shows `content` as a sheet-modal NSAlert on `window` (app-modal when
    /// nil) while it is non-nil; the same content does not show twice.
    /// Clicking a button calls action(button.id). A cancel-role button
    /// answers Esc; destructive buttons use hasDestructiveAction.
    func update(_ content: HostAlertContent?, over window: NSWindow?, action: @escaping (String) -> Void) {
        if self.content == content {
            if alert != nil { self.action = action }
            return
        }

        closeAlert()
        self.content = content
        guard let content else { return }

        let alert = Self.makeAlert(content)
        self.alert = alert
        self.action = action
        if let window {
            HostScreenPresence.beginSheet(alert, for: window) { [weak self, weak alert] response in
                guard let alert else { return }
                self?.didDismiss(alert, response: response)
            }
            Self.assignKeys(alert, content)
        } else {
            // Enter AppKit's modal loop after the current layout pass returns.
            DispatchQueue.main.async { [weak self, weak alert] in
                guard let self, let alert, self.alert === alert else { return }
                RunLoop.main.perform(inModes: [.modalPanel]) { [weak alert] in
                    MainActor.assumeIsolated { if let alert { Self.assignKeys(alert, content) } }
                }
                self.didDismiss(alert, response: alert.runModal())
            }
        }
    }

    static func makeAlert(_ content: HostAlertContent) -> NSAlert {
        let alert = HostDialogs.makeAlert()
        alert.messageText = content.title
        alert.informativeText = content.message
        for item in content.buttons {
            alert.addButton(withTitle: item.title).hasDestructiveAction = item.role == .destructive
        }
        assignKeys(alert, content)
        return alert
    }

    /// Return for the default button and Esc for the cancel button. NSAlert
    /// resets its buttons' keys as it shows, so this runs again once the
    /// alert is up.
    private static func assignKeys(_ alert: NSAlert, _ content: HostAlertContent) {
        let buttons = alert.buttons
        guard buttons.count == content.buttons.count else { return }
        let defaultIndex = content.buttons.firstIndex(where: \.isDefault)
        alert.window.defaultButtonCell = defaultIndex.flatMap { buttons[$0].cell as? NSButtonCell }
        for (index, button) in buttons.enumerated() {
            button.keyEquivalentModifierMask = []
            if content.buttons[index].role == .cancel {
                button.keyEquivalent = "\u{1B}"
            } else {
                button.keyEquivalent = index == defaultIndex ? "\r" : ""
            }
        }
    }

    private func closeAlert() {
        guard let alert else { return }
        self.alert = nil
        action = nil
        if let parent = alert.window.sheetParent {
            parent.endSheet(alert.window, returnCode: .abort)
        } else if NSApp.modalWindow === alert.window {
            NSApp.stopModal(withCode: .abort)
        }
    }

    private func didDismiss(_ alert: NSAlert, response: NSApplication.ModalResponse) {
        guard self.alert === alert, let content else { return }
        self.alert = nil
        let action = self.action
        self.action = nil

        let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        if content.buttons.indices.contains(index) {
            action?(content.buttons[index].id)
        }
    }
}

@MainActor final class HostPopoverPresenter: NSObject, NSPopoverDelegate {
    private let onUserClose: () -> Void
    private var popover: NSPopover?
    private var hasShown = false

    init(onUserClose: @escaping () -> Void = {}) {
        self.onUserClose = onUserClose
    }

    /// Shows make()'s controller in a transient NSPopover anchored to view
    /// while isShown is true; a close by the user calls onUserClose.
    func update(isShown: Bool, relativeTo view: NSView, preferredEdge: NSRectEdge, make: () -> NSViewController) {
        guard isShown else {
            hasShown = false
            let popover = self.popover
            self.popover = nil
            popover?.close()
            return
        }
        guard !hasShown, view.window != nil else { return }

        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = make()
        hasShown = true
        self.popover = popover
        HostScreenPresence.show(popover, relativeTo: view.bounds, of: view, preferredEdge: preferredEdge)
    }

    func popoverDidClose(_ notification: Notification) {
        guard let closed = notification.object as? NSPopover, popover === closed else { return }
        popover = nil
        onUserClose()
    }
}

/// An NSMenuItem that runs a closure. An item that does something has an
/// `icon` (DESIGN.md, Menus); one that chooses or switches has none.
final class HostMenuItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, icon: PhosphorIcon? = nil, keyEquivalent: String = "", action: @escaping () -> Void) {
        run = action
        super.init(title: title, action: #selector(performHostAction), keyEquivalent: keyEquivalent)
        target = self
        if let icon { showIcon(icon) }
    }

    required init(coder: NSCoder) { fatalError("Not supported") }

    @objc private func performHostAction() {
        run()
    }
}

extension NSMenuItem {
    /// The side of an icon before a menu item's title.
    static let iconSide: CGFloat = 16

    /// Shows `icon` before the title, tinted by the menu.
    func showIcon(_ icon: PhosphorIcon) { showIcon(icon.image(size: Self.iconSide)) }

    /// Shows a system symbol before the title, or nothing where macOS has no
    /// symbol of that name.
    func showIcon(symbol name: String) {
        showIcon(NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: Self.iconSide * 0.8, weight: .regular)))
    }

    /// Shows `image` before the title. macOS 27 hides a menu item's image
    /// unless the item asks for it.
    func showIcon(_ image: NSImage?) {
        self.image = image
        if #available(macOS 27.0, *) { preferredImageVisibility = .visible }
    }
}
