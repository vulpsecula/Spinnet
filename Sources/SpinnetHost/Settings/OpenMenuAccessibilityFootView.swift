import AppKit

final class OpenMenuAccessibilityFootView: OpenMenuRowContent {
    private let warning = HostIconView(.triangleAlert, size: 13, color: OpenMenuPanelView.orange)
    private let check = HostIconView(.circleCheck.solid, size: 14, color: HostStyle.rgb(0x1E9E4A))
    private let explanation = HostLabel(
        localized("Accessibility enables mouse and trackpad triggers and protected keyboard recording"),
        style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.label
    )
    private let granted = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.tertiary)
    private let enable: PanelPillButton
    private var permissionGranted = false

    init(onEnable: @escaping () -> Void) {
        enable = PanelPillButton(title: localized("Enable"), prominent: true, height: 22, action: onEnable)
        super.init()
        enable.setAccessibilityLabel(localized("Open Accessibility Settings"))
        enable.setAccessibilityTitle("")
        enable.cell?.setAccessibilityTitle("")
        explanation.lineLimit = nil
        granted.lineLimit = 1
        let status = NSMutableAttributedString(string: localized("Accessibility granted"), attributes: [
            .foregroundColor: HostStyle.dynamic(light: 0x12733A, dark: 0x5FD38A)
        ])
        status.append(NSAttributedString(string: " · " + localized("needed by the mouse and the trackpad")))
        granted.attributedText = status
        for view in [warning, check, explanation, granted, enable] { addSubview(view) }
        update(granted: false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(granted: Bool) {
        permissionGranted = granted
        for view in [warning, explanation, enable] { view.isHidden = granted }
        for view in [check, self.granted] { view.isHidden = !granted }
        needsLayout = true
    }

    private func explanationSize(width: CGFloat) -> NSSize {
        explanation.size(forWidth: width - 13 - 8 * 3 - 4 - enable.intrinsicContentSize.width)
    }

    override func height(at width: CGFloat) -> CGFloat {
        if permissionGranted { return max(14, granted.size(forWidth: width - 20).height) }
        return max(enable.intrinsicContentSize.height, explanationSize(width: width).height)
    }

    override func layout() {
        super.layout()
        func center(_ view: NSView, x: CGFloat, size: NSSize) {
            place(view, x: x, y: (bounds.height - size.height) / 2, size: size)
        }
        if permissionGranted {
            center(check, x: 0, size: check.intrinsicContentSize)
            center(granted, x: 20, size: granted.size(forWidth: bounds.width - 20))
        } else {
            center(warning, x: 0, size: warning.intrinsicContentSize)
            center(explanation, x: 21, size: explanationSize(width: bounds.width))
            let size = enable.intrinsicContentSize
            center(enable, x: bounds.width - size.width, size: size)
        }
    }
}
