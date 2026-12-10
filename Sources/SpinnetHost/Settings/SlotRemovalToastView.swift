import AppKit

/// A removal notice with a short-lived Undo action.
final class SlotRemovalToastView: HostView {
    private let label = HostLabel(style: .init(size: 12.5, weight: .medium), color: .white)
    private let undoButton: UndoButton
    private let background = CAShapeLayer()

    init(undo: @escaping () -> Void) {
        undoButton = UndoButton(undo: undo)
        super.init()
        setAccessibilityElement(false)
        label.lineLimit = 1
        background.fillColor = HostStyle.rgb(0x1C1C1E, alpha: 0.9).cgColor
        background.shadowColor = NSColor.black.cgColor
        background.shadowOpacity = 0.25
        background.shadowRadius = 15
        background.shadowOffset = NSSize(width: 0, height: -10)
        layer?.addSublayer(background)
        addSubview(label)
        addSubview(undoButton)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    var message: String {
        get { label.text }
        set {
            guard label.text != newValue else { return }
            label.text = newValue
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 16 + label.size(forWidth: .infinity).width + 10 + undoButton.intrinsicContentSize.width + 6,
               height: 36)
    }

    override func layout() {
        super.layout()
        withoutLayerActions {
            background.frame = bounds
            background.path = settingsCapsulePath(bounds)
            background.shadowPath = background.path
        }
        let text = label.size(forWidth: .infinity)
        label.frame = NSRect(x: 16, y: pixelRounded((bounds.height - text.height) / 2), width: text.width, height: text.height)
        undoButton.frame = NSRect(origin: CGPoint(x: label.frame.maxX + 10, y: 6), size: undoButton.intrinsicContentSize)
    }

    private final class UndoButton: NSButton {
        private let label = HostLabel(localized("Undo"), style: .init(size: 12.5, weight: .semibold),
                                      color: HostStyle.rgb(0x73B8FF))
        private let undo: () -> Void
        private var hoverArea: NSTrackingArea?

        init(undo: @escaping () -> Void) {
            self.undo = undo
            super.init(frame: .zero)
            installSettingsCell(title: "", action: #selector(activate))
            setAccessibilityLabel(label.text)
            label.lineLimit = 1
            label.accessibilityKind = .hidden
            addSubview(label)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override var intrinsicContentSize: NSSize {
            NSSize(width: label.size(forWidth: .infinity).width + 20, height: 24)
        }

        override func layout() {
            super.layout()
            layer?.cornerRadius = 12
            placeSettingsLabel(label, inside: bounds.insetBy(dx: 10, dy: 0))
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard settingsCapsule(bounds).contains(convert(point, from: superview)) else { return nil }
            return super.hitTest(point) == nil ? nil : self
        }

        override var focusRingMaskBounds: NSRect { bounds }
        override func drawFocusRingMask() { settingsCapsule(bounds).fill() }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let hoverArea { removeTrackingArea(hoverArea) }
            let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            hoverArea = area
        }

        override func mouseEntered(with event: NSEvent) {
            withoutLayerActions { layer?.backgroundColor = HostStyle.faded(.white, 0.1).cgColor }
        }

        override func mouseExited(with event: NSEvent) {
            withoutLayerActions { layer?.backgroundColor = nil }
        }

        override func accessibilityValue() -> Any? { nil }
        override func accessibilityRole() -> NSAccessibility.Role? { .button }
        override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

        @available(macOS, deprecated: 10.10)
        override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
            switch attribute {
            case .role: return accessibilityRole()?.rawValue
            case .children: return []
            case .value: return nil
            default: return super.accessibilityAttributeValue(attribute)
            }
        }

        @objc private func activate() { undo() }
    }
}
