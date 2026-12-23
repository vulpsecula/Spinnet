import AppKit
import CoreText
import QuartzCore

/// The segmented control (DESIGN.md): the titles side by side on a
/// Settings.fill track of radius 12 with 2 points of padding, `height` high (size.control.sm, 28, by default). The row
/// grows if the scaled titles need more space. Given a width, the segments
/// share it equally, 2 apart; at its fitting width the widest title keeps 6
/// points clear on each side. The chosen one is on a raised thumb of radius 10: Chrome.glass(1), a
/// shadow (Chrome.shadow at 0.16, radius 1, 1 down) and a 0.5-point
/// Chrome.line(0.05) hairline. The titles are 12 pt: semibold Chrome.label
/// when chosen, medium Chrome.secondary otherwise. Without that room a title
/// shrinks to 0.6 before it is cut. A new choice moves with HostMotion.settle.
/// VoiceOver reads each title as a button, the chosen one selected.
final class CapsuleSegmentedControl: HostView {
    var titles: [String] { didSet { updateButtons() } }
    /// Setting it from code moves the selection without calling onSelect.
    var selectedIndex: Int {
        didSet {
            guard oldValue != selectedIndex else { return }
            updateSelection()
            moveSelection(animated: window != nil)
        }
    }
    var onSelect: (Int) -> Void

    private static let inset: CGFloat = 2
    private static let gap: CGFloat = 2
    private let height: CGFloat
    private let icons: [PhosphorIcon?]
    private let well = SettingsCapsuleLayer()
    private let selection = SettingsCapsuleLayer()
    private var buttons: [SegmentButton] = []

    init(titles: [String], selectedIndex: Int, height: CGFloat = HostStyle.Settings.Control.sm,
         icons: [PhosphorIcon?] = [], onSelect: @escaping (Int) -> Void) {
        self.titles = titles
        self.selectedIndex = selectedIndex
        self.height = height
        self.icons = icons
        self.onSelect = onSelect
        super.init()
        well.shapeRadius = HostStyle.Settings.Radius.md
        selection.shapeRadius = HostStyle.Settings.Radius.sm
        layer?.addSublayer(well)
        layer?.addSublayer(selection)
        setAccessibilityElement(false)
        updateButtons()
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        let sizes = buttons.map(\.labelSize)
        let widest = sizes.map(\.width).max() ?? 0, count = CGFloat(sizes.count)
        return NSSize(width: (2 * Self.inset + count * (widest + 2 * SegmentButton.titlePadding) + max(0, count - 1) * Self.gap).rounded(.up),
                      height: max(height, (sizes.map(\.height).max() ?? 0) + 2 * Self.inset))
    }

    override func hostEnvironmentDidChange() {
        buttons.forEach { $0.hostEnvironmentDidChange() }
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        withoutLayerActions { well.resize(to: bounds) }
        let inner = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        guard !buttons.isEmpty, !inner.isEmpty else { return }
        let share = (inner.width - CGFloat(buttons.count - 1) * Self.gap) / CGFloat(buttons.count)
        for (index, button) in buttons.enumerated() {
            let start = inner.minX + CGFloat(index) * (share + Self.gap)
            let left = pixelRounded(start)
            let right = pixelRounded(start + share)
            let width = right - left
            let height = max(height - 2 * Self.inset, button.fitLabel(to: width, proposedWidth: share))
            button.frame = NSRect(x: left, y: pixelRounded(inner.midY - height / 2),
                                  width: width, height: height)
            // SwiftUI rounds each frame once, from the unrounded layout: the
            // title is centred in the segment's exact share.
            button.titleRect = NSRect(x: start - left, y: 0, width: share, height: height)
        }
        moveSelection(animated: false)
    }

    override func updateLayerColors() {
        withoutLayerActions {
            well.setFill(HostStyle.Settings.fill)
            selection.setFill(HostStyle.Chrome.glass(1))
            selection.setBorder(HostStyle.Chrome.line(0.05), width: 0.5)
            selection.setShadow(HostStyle.Chrome.shadow, radius: 1, down: 1, opacity: 0.16)
        }
    }

    private func updateButtons() {
        for button in buttons { button.removeFromSuperview() }
        buttons = titles.enumerated().map { index, title in
            let icon = icons.indices.contains(index) ? icons[index] : nil
            let button = SegmentButton(title: title, icon: icon, index: index, target: self, action: #selector(choose(_:)))
            addSubview(button)
            return button
        }
        setAccessibilityChildren(buttons)
        updateSelection()
        hostEnvironmentDidChange()
    }

    private func updateSelection() {
        for button in buttons { button.isChosen = button.tag == selectedIndex }
    }

    private func moveSelection(animated: Bool) {
        guard buttons.indices.contains(selectedIndex) else {
            withoutLayerActions { selection.isHidden = true }
            return
        }
        // AppKit flips a flipped view's layer geometry, so the selection
        // takes the button's frame as it is. Its artwork is symmetric.
        let rect = buttons[selectedIndex].frame
        guard rect != selection.frame || selection.isHidden else { return }
        let previous = selection.presentation() ?? selection
        let oldPosition = previous.position
        let oldBounds = previous.bounds
        withoutLayerActions {
            let wasVisible = !selection.isHidden && !selection.bounds.isEmpty
            selection.isHidden = false
            selection.resize(to: rect)
            for (key, from) in [("position", NSValue(point: oldPosition)), ("bounds", NSValue(rect: oldBounds))] {
                if animated, wasVisible, let spring = HostMotion.settle.animation(keyPath: key) as? CABasicAnimation {
                    spring.fromValue = from
                    selection.add(spring, forKey: key)
                } else {
                    selection.removeAnimation(forKey: key)
                }
            }
        }
    }

    @objc private func choose(_ button: NSButton) {
        let index = button.tag
        guard button.isEnabled, buttons.indices.contains(index), selectedIndex != index else { return }
        selectedIndex = index
        onSelect(index)
    }
}

private final class SegmentButton: NSButton, HostEnvironmentReading {
    /// What a title keeps clear on each side of its segment.
    static let titlePadding: CGFloat = 6
    private static let chosenStyle = HostStyle.Settings.Font.bodySmStrong
    private var textStyle: HostTextStyle { isChosen ? Self.chosenStyle : HostStyle.Settings.Font.bodySmMedium }
    private static let minimumScale = 0.6
    private let label: HostLabel
    private let icon: HostIconView?
    private var iconAllowance: CGFloat { icon.map { $0.size + HostStyle.Settings.glyphGap } ?? 0 }
    /// The title's size when chosen, its widest.
    private(set) var labelSize = NSSize.zero
    private var fittedWidth: (width: CGFloat, proposed: CGFloat)?
    /// Where the title is centred, in this button's coordinates; the
    /// bounds when nil.
    var titleRect: NSRect? { didSet { if titleRect != oldValue { needsLayout = true } } }
    var isChosen = false {
        didSet {
            if oldValue != isChosen {
                NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
                if let fittedWidth { _ = fitLabel(to: fittedWidth.width, proposedWidth: fittedWidth.proposed) } else { label.style = textStyle }
                needsLayout = true
            }
            refreshColors()
        }
    }

    init(title: String, icon: PhosphorIcon?, index: Int, target: AnyObject, action: Selector) {
        self.icon = icon.map { HostIconView($0, size: 14, color: HostStyle.Chrome.secondary) }
        label = HostLabel(title, style: Self.chosenStyle)
        super.init(frame: .zero)
        installSettingsCell(title: title, target: target, action: action) { [weak self] in self?.refreshColors() }
        tag = index
        label.accessibilityKind = .hidden
        label.lineLimit = 1
        label.alignment = .center
        addSubview(label)
        if let icon = self.icon { addSubview(icon) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func hostEnvironmentDidChange() {
        label.style = Self.chosenStyle
        labelSize = label.intrinsicContentSize
        label.style = textStyle
        labelSize.width += iconAllowance
        needsLayout = true
    }

    func fitLabel(to width: CGFloat, proposedWidth: CGFloat) -> CGFloat {
        fittedWidth = (width, proposedWidth)
        var style = textStyle
        if width < labelSize.width + 2 * Self.titlePadding {
            let scale = hostEnvironment.textScale
            let pointSize = style.size * scale
            let minimum = pointSize * Self.minimumScale
            // The HStack proposes the equal share before snapping the
            // segment's edges. Fit the font to that proposal in quarter points.
            let available = min(width, proposedWidth) - iconAllowance - 2 * Self.titlePadding
            func lineWidth(_ pointSize: CGFloat) -> CGFloat {
                let font = style.nsFont(scale: pointSize / style.size)
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: title, attributes: [.font: font]))
                return CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
            }
            var fitted = pointSize
            while fitted > minimum && lineWidth(fitted) > available {
                fitted = max(minimum, fitted - 0.25)
            }
            style.size = fitted / scale
        }
        if style != label.style { label.style = style }
        return label.intrinsicContentSize.height
    }

    override func layout() {
        super.layout()
        if let icon {
            let size = label.size(forWidth: max(1, bounds.width - iconAllowance))
            let x = pixelRounded((titleRect ?? bounds).midX - (size.width + iconAllowance) / 2)
            icon.frame = NSRect(x: x, y: pixelRounded(bounds.midY - icon.size / 2), width: icon.size, height: icon.size)
            label.frame = NSRect(x: x + iconAllowance, y: pixelRounded(bounds.midY - size.height / 2),
                                 width: size.width, height: size.height)
            return
        }
        placeSettingsLabel(label, inside: bounds, rounding: .down)
        if let titleRect { label.frame.origin.x = pixelRounded(titleRect.midX - label.frame.width / 2) }
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { settingsCapsule(bounds, radius: HostStyle.Settings.Radius.md).fill() }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard settingsCapsule(bounds, radius: HostStyle.Settings.Radius.md).contains(convert(point, from: superview)) else { return nil }
        return super.hitTest(point) == nil ? nil : self
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .value: return accessibilityValue()
        case .enabled: return NSNumber(value: isEnabled)
        case .selected: return NSNumber(value: isAccessibilitySelected())
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityValue() -> Any? { nil }
    override func isAccessibilitySelected() -> Bool { isChosen }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    private func refreshColors() {
        label.textColor = HostStyle.faded(isChosen ? HostStyle.Chrome.label : HostStyle.Chrome.secondary,
                                         isHighlighted && isEnabled ? 0.5 : 1)
        icon?.color = label.textColor
    }

}
