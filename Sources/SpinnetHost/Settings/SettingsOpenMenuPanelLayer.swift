import AppKit
import QuartzCore

/// Glass and the dismissing surface for the Open Menu panel.
final class SettingsOpenMenuPanelLayer: HostView {
    private let panel = NSView()
    private let glass = StageGlassView(cornerRadius: 22, veil: 0.86, blur: 30)
    private let outline = CAShapeLayer()
    private let content: NSView
    private let onOutsideClick: () -> Void
    private var transition: UInt = 0
    private var isOpen = false
    private(set) var isClosing = false

    init(content: NSView, onOutsideClick: @escaping () -> Void) {
        self.content = content
        self.onOutsideClick = onOutsideClick
        super.init()
        layer?.masksToBounds = false
        panel.wantsLayer = true
        panel.layer?.masksToBounds = false
        addSubview(panel)
        panel.addSubview(glass)
        outline.fillColor = nil
        outline.lineWidth = 0.5
        glass.layer?.addSublayer(outline)
        content.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            content.topAnchor.constraint(equalTo: panel.topAnchor),
            content.bottomAnchor.constraint(equalTo: panel.bottomAnchor)
        ])
        setAccessibilityElement(false)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        let size = content.intrinsicContentSize
        panel.frame = NSRect(x: 224, y: bounds.height - 8 - size.height, width: size.width, height: size.height)
        glass.frame = panel.bounds
        withoutLayerActions {
            outline.frame = glass.bounds
            outline.path = StageGlassView.outline(in: glass.bounds.insetBy(dx: 0.25, dy: 0.25), radius: 21.75)
        }
    }

    override func updateLayerColors() {
        withoutLayerActions {
            outline.strokeColor = HostStyle.Chrome.line(0.12).cgColor
            glass.shadow = shadow(opacity: 0.24, radius: 25, down: 18)
            panel.shadow = shadow(opacity: 0.08, radius: 3, down: 2)
        }
    }

    private func shadow(opacity: Double, radius: CGFloat, down: CGFloat) -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = HostStyle.faded(HostStyle.Chrome.shadow, opacity)
        shadow.shadowBlurRadius = radius
        shadow.shadowOffset = CGSize(width: 0, height: -down)
        return shadow
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isOpen else { return nil }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) { onOutsideClick() }

    func open(motion: HostMotion?) {
        guard !isOpen else { return }
        isOpen = true
        isClosing = false
        setAccessibilityChildren([content])
        let wasHidden = panel.isHidden
        panel.isHidden = false
        animate(visible: true, scale: 0.94, motion: motion, fromPresentation: transition != 0 && !wasHidden) {}
    }

    func close(motion: HostMotion?, completion: @escaping () -> Void) {
        isOpen = false
        isClosing = true
        setAccessibilityChildren([])
        if let window, let responder = window.firstResponder as? NSView, responder.isDescendant(of: panel) {
            window.makeFirstResponder(window.initialFirstResponder)
        }
        animate(visible: false, scale: 0.97, motion: motion, fromPresentation: true, completion: completion)
    }

    private func animate(visible: Bool, scale: CGFloat, motion: HostMotion?, fromPresentation: Bool,
                         completion: @escaping () -> Void) {
        transition &+= 1
        let current = transition
        guard let layer = panel.layer else { completion(); return }
        let reduced = HostStyle.reduceMotion
        let scaled = CATransform3D.scale(reduced ? 1 : scale, about: .zero)
        let startTransform = (fromPresentation ? layer.presentation()?.transform : nil) ?? (visible ? scaled : CATransform3DIdentity)
        let startOpacity = (fromPresentation ? layer.presentation()?.opacity : nil) ?? (visible ? 0 : 1)
        withoutLayerActions {
            layer.removeAnimation(forKey: "panelOpacity")
            layer.removeAnimation(forKey: "panelScale")
            layer.transform = visible ? CATransform3DIdentity : scaled
            layer.opacity = visible ? 1 : 0
        }
        guard let motion else { completion(); return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                if self?.transition == current { completion() }
            }
        }
        if let opacity = motion.animation(keyPath: "opacity") as? CABasicAnimation {
            opacity.fromValue = startOpacity
            layer.add(opacity, forKey: "panelOpacity")
        }
        if !reduced, let transform = motion.animation(keyPath: "transform") as? CABasicAnimation {
            transform.fromValue = NSValue(caTransform3D: startTransform)
            layer.add(transform, forKey: "panelScale")
        }
        CATransaction.commit()
    }
}
