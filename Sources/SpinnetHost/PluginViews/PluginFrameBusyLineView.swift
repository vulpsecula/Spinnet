import AppKit
import QuartzCore

final class PluginFrameBusyLineView: HostView {
    static let height: CGFloat = 2

    private let track = CALayer()
    private let sweep = CALayer()
    private(set) var isBusy = false
    private var reduceMotion: Bool
    private let motionPreference: () -> Bool
    private var storedAccessibilityRole: NSAccessibility.Role?
    private var storedAccessibilityValue: Any?

    init(reduceMotion: @escaping () -> Bool = { HostStyle.reduceMotion }) {
        motionPreference = reduceMotion
        self.reduceMotion = reduceMotion()
        super.init()
        track.masksToBounds = true
        track.opacity = 0
        track.addSublayer(sweep)
        layer?.addSublayer(track)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(motionChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
        NotificationCenter.default.addObserver(self, selector: #selector(motionChanged),
                                               name: HostStyle.reduceMotionDidChange, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    override var intrinsicContentSize: NSSize { .init(width: NSView.noIntrinsicMetric, height: Self.height) }

    func update(isBusy: Bool, label: String? = nil, help: String? = nil) {
        setAccessibilityElement(isBusy && label != nil)
        setAccessibilityRole(isBusy && label != nil ? .group : nil)
        setAccessibilityLabel(label)
        setAccessibilityHelp(help)
        guard self.isBusy != isBusy else { return }
        self.isBusy = isBusy
        let opacity = track.presentation()?.opacity ?? track.opacity
        track.opacity = isBusy ? 1 : 0
        if window != nil {
            let fade = HostMotion.settle.animation(keyPath: "opacity")
            fade.setValue(opacity, forKey: "fromValue")
            track.add(fade, forKey: "visibility")
        }
        refreshLayerColors()
        updateSweep()
    }

    override func setAccessibilityRole(_ role: NSAccessibility.Role?) {
        storedAccessibilityRole = role
        super.setAccessibilityRole(role)
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        storedAccessibilityRole
    }

    override func setAccessibilityValue(_ value: Any?) {
        storedAccessibilityValue = value
        super.setAccessibilityValue(value)
    }

    override func accessibilityValue() -> Any? {
        storedAccessibilityValue
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return storedAccessibilityRole?.rawValue
        case .value: return storedAccessibilityValue
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func updateLayerColors() {
        track.backgroundColor = HostStyle.faded(.controlAccentColor, 0.18).cgColor
        sweep.backgroundColor = NSColor.controlAccentColor.cgColor
    }

    override func layout() {
        super.layout()
        let changed = track.bounds.size != bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.frame = bounds
        track.cornerRadius = bounds.height / 2
        sweep.cornerRadius = bounds.height / 2
        sweep.frame = CGRect(x: bounds.width * 0.22, y: 0, width: bounds.width * 0.38, height: bounds.height)
        CATransaction.commit()
        if changed { updateSweep() }
    }

    @objc private func motionChanged() {
        reduceMotion = motionPreference()
        refreshLayerColors()
        updateSweep()
    }

    private func updateSweep() {
        sweep.isHidden = !isBusy
        sweep.removeAnimation(forKey: "sweep")
        guard !reduceMotion, !sweep.isHidden, bounds.width > 0 else { return }
        let animation = CABasicAnimation(keyPath: "position.x")
        animation.fromValue = -bounds.width * 0.2
        animation.toValue = bounds.width * 1.2
        animation.duration = 1.1
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        sweep.add(animation, forKey: "sweep")
    }
}
