import AppKit
import QuartzCore

final class PluginFrameBusyLineView: HostView {
    static let height: CGFloat = 2

    private let track = CALayer()
    private let sweep = CALayer()
    private(set) var isBusy = false
    private var reduceMotion: Bool
    private let motionPreference: () -> Bool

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

    override func updateLayerColors() {
        track.backgroundColor = HostStyle.faded(.controlAccentColor, reduceMotion ? 1 : 0.25).cgColor
        sweep.backgroundColor = NSColor.controlAccentColor.cgColor
    }

    override func layout() {
        super.layout()
        let changed = track.bounds.size != bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.frame = bounds
        sweep.frame = CGRect(x: -bounds.width * 0.4, y: 0, width: bounds.width * 0.4, height: bounds.height)
        CATransaction.commit()
        if changed { updateSweep() }
    }

    @objc private func motionChanged() {
        reduceMotion = motionPreference()
        refreshLayerColors()
        updateSweep()
    }

    private func updateSweep() {
        sweep.isHidden = reduceMotion || !isBusy
        sweep.removeAnimation(forKey: "sweep")
        guard !sweep.isHidden, bounds.width > 0 else { return }
        let animation = CABasicAnimation(keyPath: "position.x")
        animation.fromValue = -bounds.width * 0.2
        animation.toValue = bounds.width * 1.2
        animation.duration = 1.1
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        sweep.add(animation, forKey: "sweep")
    }
}
