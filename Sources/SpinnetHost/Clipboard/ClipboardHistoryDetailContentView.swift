import AppKit

final class ClipboardHistoryDetailContentView: HostView {
    private let titleBar: HostTitleBar
    private let content: NSView

    init(title: String, content: NSView, close: @escaping () -> Void) {
        titleBar = ClipboardHistoryControls.titleBar(title, close: close)
        self.content = content
        super.init()
        addSubview(titleBar)
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var acceptsFirstResponder: Bool { true }

    override var intrinsicContentSize: NSSize { NSSize(width: 360, height: 280) }

    override func layout() {
        super.layout()
        let titleHeight = titleBar.intrinsicContentSize.height
        titleBar.frame = NSRect(x: 0, y: 0, width: bounds.width, height: titleHeight)
        content.frame = NSRect(x: 0, y: titleHeight, width: bounds.width, height: max(0, bounds.height - titleHeight))
    }
}
