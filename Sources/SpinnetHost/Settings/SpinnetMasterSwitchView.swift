import AppKit
import QuartzCore

/// The App's icon and name above the switch for the Menu's triggers.
final class SpinnetMasterSwitchView: HostView {
    private let trigger: MenuTriggerModel
    private let icon = GeneralSettingsDecorationImage()
    private let title = HostLabel("Spinnet", style: HostStyle.Settings.Font.titleSm)
    private let stateSwitch: GlassStateSwitch
    private var lastEnabled: Bool?

    init(trigger: MenuTriggerModel) {
        self.trigger = trigger
        stateSwitch = GlassStateSwitch(label: localized("Enable Spinnet"), offTitle: localized("Inactive"),
                                       onTitle: localized("Active"), isOn: trigger.isEnabled) {
            trigger.isEnabled = $0
        }
        super.init()
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleAxesIndependently
        icon.setAccessibilityElement(false)
        icon.wantsLayer = true
        title.accessibilityKind = .hidden
        title.tracking = -0.44
        title.wantsLayer = true
        for view in [icon, title, stateSwitch] { addSubview(view) }
        observe(trigger)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: stateSwitch.intrinsicContentSize.width,
               height: HostStyle.Settings.Space.s3 + iconSide + 12 + title.size(forWidth: 0).height + 16 + stateSwitch.intrinsicContentSize.height)
    }

    /// The About header's sizes: a 68 icon over the 20 pt name (DESIGN.md, General).
    private var iconSide: CGFloat { 68 * hostEnvironment.textScale }

    override func layout() {
        super.layout()
        let titleSize = title.size(forWidth: 0)
        let switchSize = stateSwitch.intrinsicContentSize
        icon.frame = centeredFrame(size: NSSize(width: iconSide, height: iconSide), y: HostStyle.Settings.Space.s3)
        title.frame = centeredFrame(size: titleSize, y: HostStyle.Settings.Space.s3 + iconSide + 12)
        stateSwitch.frame = centeredFrame(size: switchSize, y: HostStyle.Settings.Space.s3 + iconSide + 12 + titleSize.height + 16)
    }

    private func centeredFrame(size: NSSize, y: CGFloat) -> NSRect {
        NSRect(x: pixelRounded((bounds.width - size.width) / 2), y: pixelRounded(y),
               width: size.width, height: size.height)
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
    }

    override func applyModelState() {
        let enabled = trigger.isEnabled
        guard enabled != lastEnabled else { return }
        let animate = lastEnabled != nil && window?.isVisible == true && !HostStyle.reduceMotion
        lastEnabled = enabled
        stateSwitch.isOn = enabled

        if animate, let titleLayer = title.layer {
            let transition = CATransition()
            transition.type = .fade
            transition.duration = 0.45
            transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            titleLayer.add(transition, forKey: "enabledColor")
        } else {
            title.layer?.removeAnimation(forKey: "enabledColor")
        }
        title.textColor = enabled ? HostStyle.Chrome.label : HostStyle.Chrome.secondary

        // AppKit applies the filter to the icon alone. Keep it installed in
        // both states so the two saturation values can interpolate.
        guard let iconLayer = icon.layer else { return }
        if iconLayer.filters?.isEmpty != false, let filter = CIFilter(name: "CIColorControls") { // Not localized: a Core Image filter identifier
            filter.name = "iconColor"
            iconLayer.filters = [filter]
        }
        let saturation: CGFloat = enabled ? 1 : 0.15
        let opacity: Float = enabled ? 1 : 0.75
        let saturationKey = "filters.iconColor.inputSaturation"
        let presentation = iconLayer.presentation() ?? iconLayer
        let changes: [(String, Any?, Any)] = [
            (saturationKey, presentation.value(forKeyPath: saturationKey), saturation),
            ("opacity", presentation.opacity, opacity)
        ]
        withoutLayerActions {
            if iconLayer.filters?.isEmpty == false { iconLayer.setValue(saturation, forKeyPath: saturationKey) }
            iconLayer.opacity = opacity
        }
        for (key, previous, value) in changes {
            guard animate, let previous else { iconLayer.removeAnimation(forKey: key); continue }
            let motion = CABasicAnimation(keyPath: key)
            motion.fromValue = previous
            motion.toValue = value
            motion.duration = 0.45
            motion.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            iconLayer.add(motion, forKey: key)
        }
    }
}
