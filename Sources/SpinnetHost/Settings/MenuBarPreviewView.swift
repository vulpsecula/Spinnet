import AppKit
import QuartzCore

/// A sample menu bar, with a highlight where Spinnet's Status Item appears.
final class MenuBarPreviewView: HostView {
    private static let clock = "Mon 9:41" // Not localized: a sample clock

    /// The Status Item's own template image, as StatusItemController loads it.
    private static let statusItemImage: NSImage? = {
        let url = Bundle.main.url(forResource: "StatusItemTemplate", withExtension: "pdf") // Not localized: a resource name
            ?? Bundle.module.url(forResource: "StatusItemTemplate", withExtension: "pdf") // Not localized: a resource name
        return url.flatMap(NSImage.init(contentsOf:))
    }()

    var showsStatusItem: Bool {
        didSet {
            guard oldValue != showsStatusItem else { return }
            invalidateIntrinsicContentSize()
            needsLayout = true
            updateStatusItem(animated: window?.isVisible == true && !HostStyle.reduceMotion)
        }
    }

    private let statusItem = HostView()
    private let template = NSImageView()
    private let wifi = HostIconView(.wifiHigh, size: 15, color: HostStyle.Chrome.label)
    private let battery = HostIconView(.batteryFull, size: 17, color: HostStyle.Chrome.label)
    private let search = HostIconView(.magnifyingGlass, size: 14, color: HostStyle.Chrome.label)
    private let clock = HostLabel(MenuBarPreviewView.clock,
                                  style: HostTextStyle(size: 12, weight: .medium, monospacedDigit: true),
                                  color: HostStyle.Chrome.label)
    private let border = CAShapeLayer()

    init(showsStatusItem: Bool) {
        self.showsStatusItem = showsStatusItem
        super.init()
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = 9
        border.fillColor = nil
        border.lineWidth = 0.5
        layer?.addSublayer(border)
        statusItem.layer?.cornerRadius = 6
        statusItem.layer?.cornerCurve = .continuous
        if let image = MenuBarPreviewView.statusItemImage?.copy() as? NSImage {
            image.isTemplate = true
            template.image = image
        }
        template.imageScaling = .scaleProportionallyUpOrDown
        template.contentTintColor = HostStyle.Chrome.label
        template.frame = NSRect(x: 5, y: 3, width: 16, height: 16)
        statusItem.addSubview(template)
        for view in [statusItem, wifi, battery, search, clock] { addSubview(view) }
        clock.accessibilityKind = .hidden
        setAccessibilityElement(true)
        setAccessibilityRole(.unknown)
        setAccessibilityLabel(localized("The menu bar with the Status Item"))
        setAccessibilityChildren([])
        updateStatusItem(animated: false)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var hasStatusItem: Bool { showsStatusItem && template.image != nil }

    override var intrinsicContentSize: NSSize {
        let width = 24 + 15 + 17 + 14 + clock.size(forWidth: 0).width + 3 * 14
        return NSSize(width: width + (hasStatusItem ? 26 + 14 : 0), height: 28)
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
    }

    override func layout() {
        super.layout()
        let clockSize = clock.size(forWidth: 0)
        var trailing = bounds.maxX - 12
        for (view, size): (NSView, NSSize) in [
            (clock, clockSize), (search, search.intrinsicContentSize), (battery, battery.intrinsicContentSize),
            (wifi, wifi.intrinsicContentSize), (statusItem, NSSize(width: 26, height: 22))
        ] {
            let x = trailing - size.width
            view.frame = NSRect(x: pixelRounded(x), y: pixelRounded((bounds.height - size.height) / 2),
                                width: size.width, height: size.height)
            trailing = x - 14
        }
        withoutLayerActions {
            border.frame = bounds
            border.path = StageGlassView.outline(in: bounds.insetBy(dx: 0.25, dy: 0.25), radius: 8.75)
        }
    }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.dynamic(light: 0xECF1FA, dark: 0x2C2F38, lightAlpha: 0.95, darkAlpha: 0.95).cgColor
        border.strokeColor = HostStyle.Chrome.line(0.08).cgColor
        statusItem.layer?.backgroundColor = HostStyle.faded(HostStyle.accent, 0.14).cgColor
        template.contentTintColor = HostStyle.Chrome.label
    }

    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return [] }
        return super.accessibilityAttributeValue(attribute)
    }

    private func updateStatusItem(animated: Bool) {
        guard let layer = statusItem.layer else { return }
        let opacity: Float = hasStatusItem ? 1 : 0
        let scale: CGFloat = hasStatusItem ? 1 : 0.8
        let transform = CATransform3D.scale(scale, about: CGPoint(x: 13, y: 11))
        let presentation = layer.presentation() ?? layer
        let changes: [(String, Any, Any)] = [
            ("opacity", presentation.opacity, opacity),
            ("transform", NSValue(caTransform3D: presentation.transform), NSValue(caTransform3D: transform))
        ]
        withoutLayerActions {
            layer.opacity = opacity
            layer.transform = transform
        }
        for (key, previous, value) in changes {
            guard animated, let motion = HostMotion.settle.animation(keyPath: key) as? CABasicAnimation else {
                layer.removeAnimation(forKey: key)
                continue
            }
            motion.fromValue = previous
            motion.toValue = value
            layer.add(motion, forKey: key)
        }
    }
}
