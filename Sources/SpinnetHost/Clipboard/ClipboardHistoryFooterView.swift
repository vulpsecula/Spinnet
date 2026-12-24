import AppKit
import SpinnetCore

final class ClipboardHistoryFooterView: HostView {
    private typealias Controls = ClipboardHistoryControls
    /// How many entries are listed, or how many are selected. Collecting is
    /// the normal state and goes unsaid; the banner above the list says when
    /// it is off or paused.
    let summary = Controls.label(style: HostTextStyle(size: 12, monospacedDigit: true))
    private lazy var clear = HostCapsuleButton(title: localized("Clear History"), role: .destructiveLink) { [weak self] in
        self?.onClear()
    }
    var onClear: () -> Void = {}

    override init() {
        super.init()
        summary.setAccessibilityHelp(localized("Double-click or Return to paste, ⌘⌫ to delete"))
        for view in [summary, clear] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: HostStyle.titleBarHeight)
    }

    func update(summary: String, busy: Bool) {
        self.summary.text = summary
        clear.isEnabled = !busy
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.panelContentInset
        let gap = HostStyle.Settings.Space.s2
        let center = bounds.midY
        Controls.place(clear, x: inset, centerY: center)
        let x = clear.frame.maxX + gap
        let end = bounds.width - inset
        let size = summary.intrinsicContentSize
        let width = min(size.width, max(0, end - x))
        Controls.place(summary, x: end - width, centerY: center, size: NSSize(width: width, height: size.height))
    }
}
