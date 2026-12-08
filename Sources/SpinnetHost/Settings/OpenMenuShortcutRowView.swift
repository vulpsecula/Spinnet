import AppKit

final class OpenMenuShortcutRowView: OpenMenuRowContent {
    let shortcut = ShortcutCaptureView()
    let clear: OpenMenuPlainButton

    init(onClear: @escaping () -> Void) {
        clear = OpenMenuPlainButton(title: localized("Clear keyboard shortcut"),
                                    artwork: HostIconView(.xCircle, size: 15, color: HostStyle.Chrome.tertiary),
                                    size: NSSize(width: 20, height: 32), onPress: onClear)
        super.init()
        clear.toolTip = localized("Clear optional keyboard shortcut")
        addSubview(shortcut)
        addSubview(clear)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func height(at width: CGFloat) -> CGFloat { 32 }

    override func layout() {
        super.layout()
        place(shortcut, x: 0, y: 0, size: NSSize(width: bounds.width - 26, height: 32))
        place(clear, x: bounds.width - 20, y: 0, size: clear.intrinsicContentSize)
    }
}
