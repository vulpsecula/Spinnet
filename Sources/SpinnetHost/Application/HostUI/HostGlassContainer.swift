import AppKit
import QuartzCore

/// Content clipped to the rounded material, with its shadows outside the shape.
final class HostGlassContainer: HostView {
    /// Add and constrain the content here.
    let contentView = NSView()
    var glass: HostGlass { didSet { updateMaterial() } }
    var cornerRadius: CGFloat { didSet { updateMaterial() } }

    private let backdrop: HostGlassView
    private let shadows = [CALayer(), CALayer()]

    init(glass: HostGlass, cornerRadius: CGFloat? = nil) {
        self.glass = glass
        self.cornerRadius = cornerRadius ?? glass.cornerRadius
        backdrop = HostGlassView(glass: glass, cornerRadius: self.cornerRadius)
        super.init()
        for shadow in shadows {
            shadow.cornerCurve = .continuous
            layer?.addSublayer(shadow)
        }
        backdrop.setAccessibilityElement(false)
        addSubview(backdrop)
        contentView.wantsLayer = true
        contentView.layer?.masksToBounds = true
        contentView.layer?.cornerCurve = .continuous
        contentView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentView)
        NSLayoutConstraint.activate([
            contentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentView.topAnchor.constraint(equalTo: topAnchor),
            contentView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        setAccessibilityElement(false)
        updateMaterial()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        let material = glass.shadows(dark: effectiveAppearance.isDark)
        for (index, layer) in shadows.enumerated() {
            guard material.indices.contains(index) else {
                layer.backgroundColor = nil
                layer.shadowOpacity = 0
                continue
            }
            let shadow = material[index]
            // Like the SwiftUI background, cast the shadow from a
            // nearly transparent copy of the continuous shape.
            layer.backgroundColor = NSColor.black.withAlphaComponent(0.001).cgColor
            layer.shadowOpacity = 1
            layer.shadowColor = shadow.color.cgColor
            layer.shadowRadius = shadow.blur / 2
            layer.shadowOffset = CGSize(width: 0, height: -shadow.y)
        }
    }

    override func layout() {
        super.layout()
        backdrop.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shadow in shadows {
            shadow.frame = bounds
            shadow.cornerRadius = cornerRadius
        }
        CATransaction.commit()
    }

    private func updateMaterial() {
        backdrop.update(glass: glass, cornerRadius: cornerRadius)
        contentView.layer?.cornerRadius = cornerRadius
        refreshLayerColors()
        needsLayout = true
    }
}
