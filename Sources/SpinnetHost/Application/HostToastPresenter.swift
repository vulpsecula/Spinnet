import AppKit
import SpinnetCore
import SpinnetWindowing

final class HostFeedbackPlacement {
    static let bottomInset: CGFloat = 48
    static let screenMargin: CGFloat = 8
    static let actedOnLifetime: TimeInterval = 2

    private let screens: () -> [FocusedWindowScreen]
    private let pointer: () -> NSPoint
    private let now: () -> TimeInterval
    private var actedOn: (screen: FocusedWindowScreen, at: TimeInterval)?

    init(screens: @escaping () -> [FocusedWindowScreen] = {
             NSScreen.screens.map { FocusedWindowScreen(frame: $0.frame, visibleFrame: $0.usableFrame) }
         },
         pointer: @escaping () -> NSPoint = { NSEvent.mouseLocation },
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.screens = screens
        self.pointer = pointer
        self.now = now
    }

    func commandPlacedWindow(at frame: WindowRect) {
        guard let screen = FocusedWindowScreen.holding(frame, among: screens()) else { return }
        actedOn = (screen, now())
    }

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

    static func frame(of size: NSSize, in visible: CGRect) -> NSRect {
        let centred = visible.midX - size.width / 2
        let x = max(visible.minX + screenMargin, min(centred, visible.maxX - size.width - screenMargin))
        return NSRect(x: size.width + 2 * screenMargin > visible.width ? centred : x,
                      y: visible.minY + bottomInset, width: size.width, height: size.height)
    }
}

final class HostToastPresenter {
    typealias Schedule = (TimeInterval, @escaping () -> Void) -> Void

    private let panel: HostFeedbackPanel
    private let chip = HostToastChip(text: "")
    let shadow = HostWindowShadow()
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

    var onTimeout: (() -> Void)?

    static let maximumWidth: CGFloat = 420

    func dismiss() {
        shown += 1
        shadow.hide()
        panel.orderOut(nil)
    }

    var presentationSnapshot: (message: String, isVisible: Bool, frame: NSRect) {
        (chip.text, panel.isVisible, panel.frame)
    }

    var shownChip: HostToastChip { chip }
    var takesClicks: Bool { !panel.requestedIgnoresMouseEvents }
    var canTakeFocus: Bool { panel.canBecomeKey || panel.canBecomeMain }
    var window: NSWindow { panel }
}
