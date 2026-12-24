import AppKit
import SpinnetCore
import SpinnetWindowing

/// Where the Host's feedback chip appears (DESIGN.md, Action feedback): the
/// bottom centre of a screen, its foot 48 above the visible frame, clear of
/// the Dock. The screen is the one the last Command acted on (where a moved
/// window ends up), else the one with the pointer.
final class HostFeedbackPlacement {
    /// The chip's foot above the screen's visible frame.
    static let bottomInset: CGFloat = 48
    /// Space kept between a wide chip and the screen's sides.
    static let screenMargin: CGFloat = 8
    /// How long the screen a Command acted on decides the next chip's place.
    static let actedOnLifetime: TimeInterval = 2

    private let screens: () -> [FocusedWindowScreen]
    private let pointer: () -> NSPoint
    private let now: () -> TimeInterval
    private var actedOn: (screen: FocusedWindowScreen, at: TimeInterval)?

    init(screens: @escaping () -> [FocusedWindowScreen] = {
             NSScreen.screens.map { FocusedWindowScreen(frame: $0.frame, visibleFrame: $0.visibleFrame) }
         },
         pointer: @escaping () -> NSPoint = { NSEvent.mouseLocation },
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.screens = screens
        self.pointer = pointer
        self.now = now
    }

    /// A Command left a window at `frame` (Accessibility's top-left
    /// coordinates): the next chip shows on the screen holding most of it.
    func commandPlacedWindow(at frame: WindowRect) {
        guard let screen = FocusedWindowScreen.holding(frame, among: screens()) else { return }
        actedOn = (screen, now())
    }

    /// The visible frame of the screen the next chip uses. The screen a
    /// Command acted on is used once, and only while it is fresh.
    func takeVisibleFrame() -> CGRect {
        let all = screens()
        if let actedOn, now() - actedOn.at <= Self.actedOnLifetime {
            self.actedOn = nil
            // The arrangement may have changed since: keep only a screen still there.
            if let screen = all.first(where: { $0.frame == actedOn.screen.frame }) { return screen.visibleFrame }
        }
        actedOn = nil
        let point = pointer()
        let screen = all.first { NSMouseInRect(point, $0.frame, false) } ?? all.first
        return screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    /// Horizontally centred on the visible frame, its foot `bottomInset`
    /// above it; a chip wider than the screen keeps the side margins.
    static func frame(of size: NSSize, in visible: CGRect) -> NSRect {
        let centred = visible.midX - size.width / 2
        let x = max(visible.minX + screenMargin, min(centred, visible.maxX - size.width - screenMargin))
        return NSRect(x: size.width + 2 * screenMargin > visible.width ? centred : x,
                      y: visible.minY + bottomInset, width: size.width, height: size.height)
    }
}

/// Shows a Plugin's toast that comes without a view as the Host's own
/// feedback, a small chip at the bottom centre of a screen that goes away by
/// itself, like Raycast's `showHUD` (ADR 0010), and an Action's feedback in
/// the same chip and place. It floats over every app, full-screen Spaces
/// included, and never takes focus.
final class HostToastPresenter {
    typealias Schedule = (TimeInterval, @escaping () -> Void) -> Void

    private let panel: HostFeedbackPanel
    private let chip = HostToastChip(text: "")
    let shadow = HostToastShadow()
    private let displayDuration: TimeInterval
    private let schedule: Schedule
    let placement: HostFeedbackPlacement
    private var shown = 0

    init(displayDuration: TimeInterval = 1.5, accessibilityLabel: String = localized("Spinnet toast"),
         placement: HostFeedbackPlacement = HostFeedbackPlacement(),
         schedule: @escaping Schedule = { delay, operation in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: operation)
    }) {
        self.displayDuration = displayDuration
        self.schedule = schedule
        self.placement = placement
        panel = HostFeedbackPanel(contentRect: NSRect(x: 0, y: 0, width: 120, height: 36))
        panel.ignoresMouseEvents = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.setAccessibilityLabel(accessibilityLabel)

        chip.castsShadow = false
        panel.contentView = chip
    }

    func show(_ message: String) {
        present(for: displayDuration) { chip in
            chip.text = message
            chip.symbolName = HostToastChip.symbol(for: message)
        }
    }

    /// Shows the chip at its screen's bottom centre as `configure` leaves
    /// it, starting from a plain toast. It goes away after `duration`, or stays until it
    /// is shown again or dismissed when `duration` is nil. Only a chip with
    /// an action takes clicks; none takes focus.
    func present(for duration: TimeInterval?, _ configure: (HostToastChip) -> Void) {
        chip.reason = nil
        chip.showsSpinner = false
        chip.isActionFeedback = false
        chip.setAction(nil)
        configure(chip)
        chip.layoutSubtreeIfNeeded()
        let fitted = chip.intrinsicContentSize
        let size = NSSize(width: min(fitted.width, Self.maximumWidth), height: fitted.height)
        panel.ignoresMouseEvents = chip.actionTitle == nil
        panel.setFrame(HostFeedbackPlacement.frame(of: size, in: placement.takeVisibleFrame()), display: true)
        let message = [chip.text, chip.reason].compactMap { $0 }.joined(separator: "\n")
        panel.setAccessibilityValue(message)
        panel.orderFrontRegardless()
        shadow.show(behind: panel, cornerRadius: chip.layer?.cornerRadius ?? HostStyle.Radius.chip)
        NSAccessibility.post(element: panel, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        shown += 1
        let current = shown
        guard let duration else { return }
        schedule(duration) { [weak self] in
            guard let self, self.shown == current else { return }
            self.dismiss()
            self.onTimeout?()
        }
    }

    /// Called when a shown chip goes away by itself.
    var onTimeout: (() -> Void)?

    /// The widest a chip grows; its text truncates past this.
    static let maximumWidth: CGFloat = 420

    func dismiss() {
        shown += 1
        shadow.hide()
        panel.orderOut(nil)
    }

    var presentationSnapshot: (message: String, isVisible: Bool, frame: NSRect) {
        (chip.text, panel.isVisible, panel.frame)
    }

    /// The chip as shown, for tests.
    var shownChip: HostToastChip { chip }
    var takesClicks: Bool { !panel.requestedIgnoresMouseEvents }
    var canTakeFocus: Bool { panel.canBecomeKey || panel.canBecomeMain }
    /// The window the chip is shown in, for tests.
    var window: NSWindow { panel }
}
