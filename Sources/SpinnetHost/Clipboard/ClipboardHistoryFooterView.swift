import AppKit
import SpinnetCore

final class ClipboardHistoryFooterView: HostView {
    private typealias Controls = ClipboardHistoryControls
    private let dot = NSView()
    private let summary = Controls.label(style: Controls.caption)
    private var state: ClipboardHistorySnapshot.State = .collecting
    private lazy var delete = ClipboardHistoryButton(localized("Delete"), small: true, image: Controls.symbol("trash", size: 11, margins: NSEdgeInsets(top: 0, left: 0, bottom: 1, right: 5.5))) {
        [weak self] in self?.onDelete()
    }
    private lazy var paste = ClipboardHistoryButton(localized("Paste"), small: true) { [weak self] in self?.onPaste() }
    var onDelete: () -> Void = {}
    var onPaste: () -> Void = {}

    override init() {
        super.init()
        summary.truncationMode = .middle
        delete.hasDestructiveAction = true
        delete.bezelStyle = .flexiblePush
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        dot.setAccessibilityElement(false)
        for view in [dot, summary, delete, paste] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: delete.isHidden ? 29 : 36.5)
    }

    func update(state: ClipboardHistorySnapshot.State, summary: String, selectionCount: Int, busy: Bool) {
        self.state = state
        self.summary.text = summary
        delete.title = selectionCount == 1 ? localized("Delete") : localized("Delete \(selectionCount)")
        delete.preferredSize = nil
        // SwiftUI's small bordered button grows to 20.5 points around its
        // Label's icon.
        delete.preferredSize = NSSize(width: delete.intrinsicContentSize.width, height: 20.5)
        delete.accessibleName = delete.title
        delete.isHidden = selectionCount == 0
        delete.isEnabled = !busy
        paste.isHidden = selectionCount != 1
        refreshLayerColors()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func updateLayerColors() {
        let color: NSColor = switch state {
        case .collecting: .systemGreen
        case .paused: .systemOrange
        case .off: .systemGray
        }
        withoutLayerActions { dot.layer?.backgroundColor = color.cgColor }
    }

    override func layout() {
        super.layout()
        let center = bounds.height / 2
        Controls.place(dot, x: 16, centerY: center, size: NSSize(width: 7, height: 7))
        let end = Controls.placeTrailing([delete, paste].filter { !$0.isHidden }, edge: bounds.width - 16, centerY: center, spacing: 10)
        Controls.place(summary, x: 33, centerY: center,
                       size: NSSize(width: max(0, min(end - 33, summary.intrinsicContentSize.width)), height: 13))
    }
}
