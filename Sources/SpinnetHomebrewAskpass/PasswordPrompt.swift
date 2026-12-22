import AppKit
import SpinnetWindowing

/// The password window, drawn after the system's own authorization prompt: a
/// lock with Spinnet's icon, the request, the account, the password, and full
/// width OK and Cancel buttons.
///
/// sudo starts this helper in the background, and macOS no longer lets a
/// background process take activation, so the window is a non-activating
/// panel: it becomes key, and takes typing, without activating the helper.
final class PasswordPrompt: NSObject, NSWindowDelegate {
    private static let width: CGFloat = 260
    private static let textInset: CGFloat = 24
    private static let controlInset: CGFloat = 16

    let panel: NSPanel
    let password = PromptSecureField()
    private var response: NSApplication.ModalResponse = .cancel

    init(command: String, hostIcon: NSImage?) {
        panel = PasswordPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 300),
                              styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        super.init()
        panel.title = "Spinnet"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.hidesOnDeactivate = false
        panel.level = .modalPanel
        // HostPanel keeps it on the Desktop the user is on, over full-screen Apps.
        panel.collectionBehavior = [.fullScreenAuxiliary]
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.delegate = self
        layOut(command: command, hostIcon: hostIcon)
    }

    /// Shows the window and runs it modally until OK, Cancel or `abort()`.
    func run() -> NSApplication.ModalResponse {
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(password)
        if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        let answer = NSApp.runModal(for: panel)
        panel.orderOut(nil)
        return answer
    }

    func abort() {
        NSApp.abortModal()
        panel.orderOut(nil)
    }

    @objc private func confirm() { NSApp.stopModal(withCode: .OK) }
    @objc private func cancel() { NSApp.stopModal(withCode: .cancel) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        cancel()
        return false
    }

    private func layOut(command: String, hostIcon: NSImage?) {
        let content = NSView()
        content.setAccessibilityRole(.group)
        let inner = Self.width - Self.textInset * 2
        let field = Self.width - Self.controlInset * 2

        let icon = PasswordPromptIcon(hostIcon: hostIcon)
        let title = label("Spinnet wants permission to run Homebrew.",
                          font: .boldSystemFont(ofSize: 13), color: .labelColor)
        let subtitle = label("Enter your password to continue with “Spinnet”.",
                             font: .systemFont(ofSize: 13), color: .secondaryLabelColor)
        let commandLabel = label(command, font: .monospacedSystemFont(ofSize: 11, weight: .regular),
                                 color: .secondaryLabelColor)
        commandLabel.isSelectable = true
        commandLabel.lineBreakMode = .byCharWrapping
        commandLabel.maximumNumberOfLines = 4
        commandLabel.setAccessibilityLabel("Command")

        let account = PromptField(string: NSFullUserName().isEmpty ? NSUserName() : NSFullUserName())
        account.isEditable = false
        account.isSelectable = false
        account.setAccessibilityLabel("User Name")
        for field in [account, password as NSTextField] {
            field.isBezeled = false
            field.isBordered = false
            field.drawsBackground = false
            field.font = .systemFont(ofSize: 13)
            field.textColor = .labelColor
            field.focusRingType = .exterior
        }
        password.placeholderString = "Password"
        password.setAccessibilityLabel("Password")

        let ok = button("OK", action: #selector(confirm))
        ok.keyEquivalent = "\r"
        let cancel = button("Cancel", action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"

        // Top-down layout, measured from the system prompt at 2x.
        var y: CGFloat = 24
        var frames: [(NSView, NSRect)] = []
        frames.append((icon, NSRect(x: Self.textInset, y: y, width: 54, height: 50)))
        y += 50 + 14
        for (text, gap) in [(title, 4.0), (subtitle, 10.0), (commandLabel, 20.0)] {
            let height = ceil(text.sizeThatFits(NSSize(width: inner, height: .greatestFiniteMagnitude)).height)
            frames.append((text, NSRect(x: Self.textInset, y: y, width: inner, height: height)))
            y += height + gap
        }
        frames.append((account, NSRect(x: Self.controlInset, y: y, width: field, height: 24)))
        y += 24 + 12
        frames.append((password, NSRect(x: Self.controlInset, y: y, width: field, height: 24)))
        y += 24 + 18
        frames.append((ok, NSRect(x: Self.controlInset, y: y, width: field, height: 28)))
        y += 28 + 8
        frames.append((cancel, NSRect(x: Self.controlInset, y: y, width: field, height: 28)))
        y += 28 + 16

        content.frame = NSRect(x: 0, y: 0, width: Self.width, height: y)
        for (view, frame) in frames {
            view.frame = NSRect(x: frame.minX, y: y - frame.maxY, width: frame.width, height: frame.height)
            content.addSubview(view)
        }
        panel.setContentSize(content.frame.size)
        panel.contentView = content
        panel.initialFirstResponder = password
        account.nextKeyView = password
        password.nextKeyView = ok
        ok.nextKeyView = cancel
        cancel.nextKeyView = password
    }

    private func label(_ text: String, font: NSFont, color: NSColor) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = font
        label.textColor = color
        label.isSelectable = false
        return label
    }

    private func button(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .push
        button.controlSize = .large
        return button
    }
}

/// A panel that takes key status while its process stays inactive.
private final class PasswordPanel: HostPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// The system prompt's lock in a light disc, badged with the requesting
/// App's icon.
private final class PasswordPromptIcon: NSView {
    private let hostIcon: NSImage?

    init(hostIcon: NSImage?) {
        self.hostIcon = hostIcon
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let disc = NSRect(x: 0, y: 0, width: 46, height: 46)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.18)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = NSSize(width: 0, height: -0.5)
        shadow.set()
        NSColor(white: 0.96, alpha: 1).setFill()
        NSBezierPath(ovalIn: disc).fill()
        NSGraphicsContext.restoreGraphicsState()

        let configuration = NSImage.SymbolConfiguration(pointSize: 24, weight: .regular)
            .applying(.init(paletteColors: [.black]))
        if let lock = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) {
            let size = lock.size
            lock.draw(in: NSRect(x: disc.midX - size.width / 2, y: disc.midY - size.height / 2,
                                 width: size.width, height: size.height))
        }
        if let hostIcon {
            hostIcon.draw(in: NSRect(x: 30, y: 30, width: 22, height: 22), from: .zero,
                          operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }
}

/// The prompt's filled, borderless field, its text centred in 24 points.
final class PromptField: NSTextField {
    override class var cellClass: AnyClass? {
        get { PromptFieldCell.self }
        set {}
    }

    override func draw(_ dirtyRect: NSRect) {
        PromptFieldStyle.drawFill(in: bounds)
        super.draw(dirtyRect)
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { PromptFieldStyle.shape(bounds).fill() }
}

final class PromptSecureField: NSSecureTextField {
    override class var cellClass: AnyClass? {
        get { PromptSecureFieldCell.self }
        set {}
    }

    override func draw(_ dirtyRect: NSRect) {
        PromptFieldStyle.drawFill(in: bounds)
        super.draw(dirtyRect)
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { PromptFieldStyle.shape(bounds).fill() }
}

private enum PromptFieldStyle {
    static func shape(_ rect: NSRect) -> NSBezierPath { NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7) }

    static func drawFill(in rect: NSRect) {
        NSColor.quaternaryLabelColor.setFill()
        shape(rect).fill()
    }

    /// The text's rectangle: inset 8 points, one line tall, centred.
    static func textRect(_ bounds: NSRect, font: NSFont?) -> NSRect {
        let font = font ?? .systemFont(ofSize: 13)
        let height = ceil(font.ascender - font.descender + font.leading)
        return NSRect(x: bounds.minX + 8, y: bounds.minY + floor((bounds.height - height) / 2),
                      width: max(0, bounds.width - 16), height: height)
    }
}

private final class PromptFieldCell: NSTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect { PromptFieldStyle.textRect(rect, font: font) }

    // The field editor takes the same centred rectangle as the drawn text.
    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                       delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj,
                   delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                         delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj,
                     delegate: delegate, start: selStart, length: selLength)
    }
}

private final class PromptSecureFieldCell: NSSecureTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect { PromptFieldStyle.textRect(rect, font: font) }

    // The field editor takes the same centred rectangle as the drawn text.
    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                       delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj,
                   delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                         delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj,
                     delegate: delegate, start: selStart, length: selLength)
    }
}
