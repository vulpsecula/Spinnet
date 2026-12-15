import AppKit
import SpinnetCore

final class ClipboardHistoryFooterView: HostView {
    private typealias Controls = ClipboardHistoryControls
    private let dot = HostView()
    private let summary = Controls.label(style: Controls.callout)
    private var state: ClipboardHistorySnapshot.State = .collecting
    private lazy var clear = HostCapsuleButton(title: localized("Clear History…"), role: .destructiveText) { [weak self] in
        self?.onClear()
    }
    var onClear: () -> Void = {}

    override init() {
        super.init()
        summary.truncationMode = .middle
        summary.setAccessibilityHelp(localized("Double-click or Return to paste · ⌘⌫ to delete"))
        dot.layer?.cornerRadius = 4
        dot.setAccessibilityElement(false)
        for view in [dot, summary, clear] { addSubview(view) }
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
        let color: NSColor = switch state {
        case .collecting: HostStyle.Status.done
        case .paused: HostStyle.Status.needsAttention
        case .off: .systemGray
        }
        withoutLayerActions { dot.layer?.backgroundColor = color.cgColor }
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.Space.s5
        let gap = HostStyle.Settings.Space.s2
        let center = bounds.midY
        Controls.place(clear, x: inset, centerY: center)
        let x = clear.frame.maxX + gap
        let end = bounds.width - inset
        let size = summary.intrinsicContentSize
        let width = min(size.width, max(0, end - x - 16))
        let start = end - width
        Controls.place(dot, x: start - 16, centerY: center, size: NSSize(width: 8, height: 8))
        Controls.place(summary, x: start, centerY: center, size: NSSize(width: width, height: size.height))
    }
}
