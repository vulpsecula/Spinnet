import AppKit

/// The removal target shown while a Slot is dragged. The capsule sits
/// `margin` inside the view, so grown to 1.08 with its shadow it still
/// draws inside the view, whatever clips the view to its bounds.
final class SlotRemoveWellView: HostView {
    static let margin: CGFloat = 18
    static let hotScale: CGFloat = 1.08
    static let shadowRadius: CGFloat = 10
    static let shadowDrop: CGFloat = 6

    var isHot = false {
        didSet {
            guard isHot != oldValue else { return }
            refreshLayerColors()
            updateScale(animated: true)
        }
    }

    private let surface = HostView()
    private let glass = StageGlassView(cornerRadius: 22, veil: 0.42, blur: 20, saturation: 1.4)
    private let glassMask = CAShapeLayer()
    private let tintOverlay = HostView()
    private let capsule = CAShapeLayer()
    private let outline = CAShapeLayer()
    private let icon = HostIconView(.trash2, size: 18)
    private let label = HostLabel(localized("Release to remove"), style: .init(size: 13, weight: .semibold))

    override init() {
        super.init()
        addSubview(surface)
        surface.addSubview(glass)
        glass.layer?.mask = glassMask
        surface.addSubview(tintOverlay)
        tintOverlay.setAccessibilityElement(false)
        tintOverlay.layer?.addSublayer(capsule)
        outline.lineWidth = 1
        outline.fillColor = nil
        tintOverlay.layer?.addSublayer(outline)
        surface.addSubview(icon)
        surface.addSubview(label)
        label.lineLimit = 1
        label.accessibilityKind = .hidden
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(label.text)
        setAccessibilityChildren([])
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func setStageSpace(_ space: NSView) {
        glass.setEditorStageSpace(space)
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 2 * 20 + 18 + 8 + label.size(forWidth: .infinity).width + 2 * Self.margin,
               height: 44 + 2 * Self.margin)
    }

    /// The capsule's frame in the view.
    var capsuleFrame: NSRect { bounds.insetBy(dx: Self.margin, dy: Self.margin) }

    override func layout() {
        super.layout()
        withoutLayerActions { surface.layer?.transform = CATransform3DIdentity }
        surface.frame = capsuleFrame
        let local = surface.bounds
        glass.frame = local
        tintOverlay.frame = local
        icon.frame = NSRect(x: 20, y: 13, width: 18, height: 18)
        let text = label.size(forWidth: .infinity)
        label.frame = NSRect(x: 46, y: pixelRounded((local.height - text.height) / 2), width: text.width, height: text.height)
        withoutLayerActions {
            let path = settingsCapsulePath(local)
            glassMask.frame = local
            glassMask.path = path
            capsule.frame = local
            capsule.path = path
            outline.frame = local
            outline.path = settingsCapsulePath(local.insetBy(dx: 0.5, dy: 0.5))
            surface.layer?.shadowPath = path
        }
        updateScale(animated: false)
    }

    override func updateLayerColors() {
        let red = HostStyle.rgb(effectiveAppearance.isDark ? 0xFF8A8E : 0xB3261E)
        let tint = isHot ? .white : red
        label.textColor = tint
        icon.color = tint
        glass.veil = effectiveAppearance.isDark ? 0.3 : 0.42
        withoutLayerActions {
            capsule.fillColor = HostStyle.rgb(0xE5484D, alpha: isHot ? 0.92 : 0).cgColor
            outline.strokeColor = HostStyle.rgb(0xE5484D, alpha: isHot ? 0 : 0.35).cgColor
            surface.layer?.shadowColor = NSColor.black.cgColor
            surface.layer?.shadowOpacity = isHot ? 0.18 : 0.08
            surface.layer?.shadowRadius = Self.shadowRadius
            surface.layer?.shadowOffset = NSSize(width: 0, height: -Self.shadowDrop)
        }
    }

    private func updateScale(animated: Bool) {
        guard let layer = surface.layer else { return }
        let local = surface.bounds
        let transform = CATransform3D.scale(isHot ? Self.hotScale : 1, about: CGPoint(x: local.midX, y: local.midY))
        let previous = layer.presentation()?.transform ?? layer.transform
        withoutLayerActions { layer.transform = transform }
        if animated, !isHidden, window?.isVisible == true,
           let animation = HostMotion.settle.animation(keyPath: "transform") as? CABasicAnimation {
            animation.fromValue = NSValue(caTransform3D: previous)
            animation.toValue = NSValue(caTransform3D: transform)
            layer.add(animation, forKey: "hot")
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func accessibilityFrame() -> NSRect {
        guard !HostStyle.reduceTransparency, let window, let space = glass.hostEnvironment.settingsStageSpace else {
            return window.map { $0.convertToScreen(convert(capsuleFrame, to: nil)) } ?? .zero
        }
        // The original combined element includes both the stage image's
        // layout footprint and its offset footprint before the capsule clip.
        let stageSize = hostEnvironment.settingsStage.size
        let factor: CGFloat = isHot ? Self.hotScale : 1
        let well = convert(capsuleFrame, to: space)
        let scaled = well.insetBy(dx: well.width * (1 - factor) / 2, dy: well.height * (1 - factor) / 2)
        let image = NSRect(origin: scaled.origin, size: NSSize(width: stageSize.width * factor,
                                                              height: stageSize.height * factor))
        let offsetImage = image.offsetBy(dx: -scaled.minX * factor, dy: -scaled.minY * factor)
        return window.convertToScreen(space.convert(image.union(offsetImage), to: nil))
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.staticText.rawValue
        case .value: return label.text
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
