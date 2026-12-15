import AppKit
import QuartzCore

final class PluginFrameToastView: PageLayoutView {
    private let chip = HostToastChip(text: "")
    private(set) var text: String?
    private var visibilityChange = 0
    private let bottomInset = HostStyle.Settings.Space.s6 + 2

    override init() {
        super.init()
        chip.isHidden = true
        chip.alphaValue = 0
        addSubview(chip)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ text: String?, animated: Bool) {
        guard self.text != text else { return }
        let wasVisible = self.text != nil
        self.text = text
        let isVisible = text != nil
        if let text {
            chip.text = text
            chip.symbolName = HostToastChip.symbol(for: text)
            chip.isHidden = false
        }
        chip.setAccessibilityElement(isVisible)
        invalidatePageLayout()
        guard animated, wasVisible != isVisible else {
            chip.alphaValue = isVisible ? 1 : 0
            chip.isHidden = !isVisible
            return
        }
        visibilityChange += 1
        let change = visibilityChange
        let opacity = HostMotion.settle.animation(keyPath: "opacity")
        opacity.setValue(chip.layer?.presentation()?.opacity ?? Float(chip.alphaValue), forKey: "fromValue")
        opacity.setValue(isVisible ? 1 : 0, forKey: "toValue")
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            if let self, !isVisible, self.visibilityChange == change, self.text == nil {
                self.chip.isHidden = true
            }
        }
        chip.alphaValue = isVisible ? 1 : 0
        chip.layer?.add(opacity, forKey: "visibility")
        if !HostStyle.reduceMotion {
            let scale = HostMotion.settle.animation(keyPath: "transform")
            let width = superview?.bounds.width ?? preferredWidth
            let size = size(forWidth: width)
            let centre = CGPoint(x: size.width / 2, y: (size.height - bottomInset) / 2)
            let small = CATransform3D.scale(0.94, about: centre)
            scale.setValue(NSValue(caTransform3D: isVisible ? small : CATransform3DIdentity), forKey: "fromValue")
            scale.setValue(NSValue(caTransform3D: isVisible ? CATransform3DIdentity : small), forKey: "toValue")
            chip.layer?.add(scale, forKey: "scale")
        }
        CATransaction.commit()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func size(forWidth width: CGFloat) -> NSSize {
        guard text != nil || !chip.isHidden else { return .zero }
        let size = chip.intrinsicContentSize
        return .init(width: min(width, size.width), height: size.height + bottomInset)
    }

    override func layout() {
        super.layout()
        place(chip, y: 0, size: .init(width: bounds.width, height: max(0, bounds.height - bottomInset)))
    }
}
