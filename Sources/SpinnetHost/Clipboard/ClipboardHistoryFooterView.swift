import AppKit
import SpinnetCore

final class ClipboardHistoryFooterView: HostView {
    private typealias Controls = ClipboardHistoryControls
    /// Collecting state in a status pill: Collecting (green dot), Paused
    /// (orange), Off (grey).
    let summary = SettingsStatusPill(text: "")
    private var state: ClipboardHistorySnapshot.State = .collecting
    private lazy var clear = HostCapsuleButton(title: localized("Clear History…"), role: .destructiveLink) { [weak self] in
        self?.onClear()
    }
    var onClear: () -> Void = {}

    override init() {
        super.init()
        summary.setAccessibilityHelp(localized("Double-click or Return to paste · ⌘⌫ to delete"))
        for view in [summary, clear] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: HostStyle.titleBarHeight)
    }

    func update(state: ClipboardHistorySnapshot.State, summary: String, busy: Bool) {
        self.state = state
        self.summary.text = summary
        clear.isEnabled = !busy
        refreshLayerColors()
        needsLayout = true
    }

    override func updateLayerColors() {
        summary.tone = switch state {
        case .collecting: .good
        case .paused: .attention
        case .off: .neutral
        }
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
