import AppKit
import SpinnetCore

/// The padding and continuous background of a Component Style.
class PageBoxStyleView: PageLayoutView {
    var boxStyle: PluginPageStyle? {
        didSet {
            layer?.cornerRadius = CGFloat(boxStyle?.cornerRadius ?? 0)
            refreshLayerColors()
            invalidatePageLayout()
        }
    }

    var padding: CGFloat { CGFloat(boxStyle?.padding ?? 0) }

    override init() {
        super.init()
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        layer?.backgroundColor = boxStyle?.background?.nsColor.cgColor
    }
}
