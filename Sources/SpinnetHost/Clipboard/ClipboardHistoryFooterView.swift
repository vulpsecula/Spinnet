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
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        dot.setAccessibilityElement(false)
        for view in [dot, summary, delete, paste] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        sizeDelete()
        invalidateIntrinsicContentSize()
        superview?.needsLayout = true
    }

    /// SwiftUI's footer is 36.5 points tall with the buttons, 29 without;
    /// on a 1x display it rounds to 36 but keeps centring its row 18.25
    /// points up from the bottom.
    private var nominalHeight: CGFloat { delete.isHidden ? 29 : 36.5 }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: pixelRounded(nominalHeight, .down))
    }

    /// SwiftUI's small bordered button grows to 20.5 points around its
    /// Label's icon, rounded down to the pixel grid. Only the flexible bezel
    /// draws at that height; at 1x the button is the regular 20 points.
    private func sizeDelete() {
        delete.preferredSize = nil
        let height = pixelRounded(20.5, .down)
        delete.bezelStyle = height > 20 ? .flexiblePush : .rounded
        delete.preferredSize = NSSize(width: delete.intrinsicContentSize.width, height: height)
    }

    func update(state: ClipboardHistorySnapshot.State, summary: String, selectionCount: Int, busy: Bool) {
        self.state = state
        self.summary.text = summary
        delete.title = selectionCount == 1 ? localized("Delete") : localized("Delete \(selectionCount)")
        sizeDelete()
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
        let center = bounds.height - nominalHeight / 2
        Controls.place(dot, x: 16, centerY: center, size: NSSize(width: 7, height: 7))
        let end = Controls.placeTrailing([delete, paste].filter { !$0.isHidden }, edge: bounds.width - 16, centerY: center, spacing: 10)
        Controls.place(summary, x: 33, centerY: center,
                       size: NSSize(width: max(0, min(end - 33, summary.intrinsicContentSize.width)), height: 13))
    }
}
