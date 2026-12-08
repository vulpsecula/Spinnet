import AppKit
import SpinnetCore
import SpinnetWindowing
import SwiftUI

/// About's Activation card: the Trial or Activation, and where to enter an
/// Activation Code.
struct ActivationSection: View {
    @ObservedObject var activation: ActivationModel
    let openURL: (URL) -> Bool
    @FocusState private var codeFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(activation.statusText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(activation.statusText)
                if case .activated(let code) = activation.state {
                    Text(localized("Serial \(code.displaySerial)"))
                        .font(.system(size: 12).monospaced())
                        .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 13)
            if activation.acceptsCode {
                SettingsRowDivider()
                HStack(alignment: .top, spacing: 8) {
                    TextField(localized("Activation Code"), text: $activation.codeDraft,
                              prompt: Text(verbatim: "SPN1-…"), axis: .vertical) // Not localized: the code format
                        .lineLimit(1...4)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13).monospaced())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(minHeight: 30)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(SwiftUIHostStyle.Chrome.well(0.06)))
                        .focused($codeFieldFocused)
                        .onSubmit { activation.activate() }
                        .accessibilityLabel(localized("Activation Code"))
                    Button(localized("Activate")) { activation.activate() }
                        .buttonStyle(PanelPillButtonStyle(prominent: true))
                        .keyboardShortcut(.defaultAction)
                        .disabled(activation.codeDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .padding(.top, 2)
                    if let url = activation.purchaseURL {
                        Button(localized("Buy Spinnet…")) { _ = openURL(url) }
                            .buttonStyle(PanelPillButtonStyle(prominent: false))
                            .padding(.top, 2)
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, activation.activationError == nil ? 14 : 6)
                if let error = activation.activationError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 12)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCard()
        .onAppear { activation.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: ActivationModel.focusCodeField)) { _ in
            codeFieldFocused = true
        }
    }
}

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
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    private func finish(_ then: () -> Void) {
        close()
        then()
    }
}

final class ActivationReminderContent: HostView {
    private let heading = HostLabel(localized("Your Spinnet Trial has ended"),
                                    style: HostTextStyle(size: 15, weight: .semibold))
    private let explanation = HostLabel(
        localized("Every feature keeps working. If Spinnet is useful to you, an Activation Code supports its development and removes this reminder."),
        color: .secondaryLabelColor)
    private let laterButton: ActivationReminderButton
    private let codeButton: ActivationReminderButton
    private let buyButton: ActivationReminderButton?

    private let width: CGFloat = 420
    private let inset: CGFloat = 20
    private let spacing: CGFloat = 14
    private let buttonSpacing: CGFloat = 8

    init(purchaseURL: URL?, buy: @escaping (URL) -> Void, enterCode: @escaping () -> Void,
         later: @escaping () -> Void) {
        laterButton = ActivationReminderButton(title: localized("Later"), action: later)
        codeButton = ActivationReminderButton(title: localized("Enter Activation Code…"), action: enterCode)
        buyButton = purchaseURL.map { url in
            ActivationReminderButton(title: localized("Buy Spinnet…")) { buy(url) }
        }
        super.init()
        // As .keyboardShortcut(.cancelAction) and (.defaultAction) set them:
        // Buy is the window's default button, drawn in the accent colour.
        laterButton.keyEquivalent = "\u{1b}"
        buyButton?.keyEquivalent = "\r"
        heading.accessibilityKind = .heading
        for label in [heading, explanation] {
            label.updateHostEnvironment { $0.textScale = 1 }
            addSubview(label)
        }
        for button in buttons { addSubview(button) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var buttons: [ActivationReminderButton] { [laterButton, codeButton] + [buyButton].compactMap { $0 } }
    private var contentWidth: CGFloat { width - 2 * inset }
    private var buttonHeight: CGFloat { buttons.map(\.intrinsicContentSize.height).max() ?? 0 }

    override var fittingSize: NSSize {
        NSSize(width: width, height: 2 * inset + 2 * spacing + buttonHeight
               + heading.size(forWidth: contentWidth).height + explanation.size(forWidth: contentWidth).height)
    }

    override func layout() {
        super.layout()
        var y = inset
        for label in [heading, explanation] {
            let size = label.size(forWidth: contentWidth)
            label.frame = NSRect(x: inset, y: pixelRounded(y), width: contentWidth, height: size.height)
            y += size.height + spacing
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

private final class ActivationReminderButton: NSButton {
    private let label: HostLabel
    private let invoke: () -> Void

    init(title: String, action: @escaping () -> Void) {
        label = HostLabel(title)
        invoke = action
        super.init(frame: .zero)
        cell = ActivationReminderButtonCell(textCell: title)
        self.title = title
        bezelStyle = .push
        setButtonType(.momentaryPushIn)
        target = self
        self.action = #selector(press)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityChildren([])
        setAccessibilityLabel(title)
        label.updateHostEnvironment { $0.textScale = 1 }
        label.accessibilityKind = .hidden
        label.quantizesGlyphs = false
        label.lineLimit = 1
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }

    override var keyEquivalent: String { didSet { refreshLabelColor() } }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        if let window {
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(windowKeyChanged), name: name, object: window)
            }
        }
        refreshLabelColor()
    }

    @objc private func windowKeyChanged() { refreshLabelColor() }

    /// The default button's title is white on the accent while its window
    /// is key, as AppKit draws it.
    private func refreshLabelColor() {
        let drawnAsDefault = keyEquivalent == "\r" && window?.isKeyWindow == true
        label.textColor = drawnAsDefault ? .alternateSelectedControlTextColor : .labelColor
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: label.size(forWidth: .infinity).width + 24, height: 24)
    }

    override func layout() {
        super.layout()
        placeSettingsLabel(label, inside: bounds)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.button.rawValue
        case .children: return []
        case .description: return title
        case .title, .value: return nil
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { nil }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @objc private func press() { invoke() }
}

private final class ActivationReminderButtonCell: NSButtonCell {
    override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in controlView: NSView) -> NSRect {
        frame
    }
}

struct ActivationReminderView: View {
    let purchaseURL: URL?
    let buy: (URL) -> Void
    let enterCode: () -> Void
    let later: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(localized("Your Spinnet Trial has ended"))
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(localized("Every feature keeps working. If Spinnet is useful to you, an Activation Code supports its development and removes this reminder."))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(localized("Later"), action: later).keyboardShortcut(.cancelAction)
                Button(localized("Enter Activation Code…"), action: enterCode)
                if let purchaseURL {
                    Button(localized("Buy Spinnet…")) { buy(purchaseURL) }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
