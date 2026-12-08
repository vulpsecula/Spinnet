import AppKit
import SpinnetCore

final class PageImageComponentView: PageLayoutView {
    private let picture = NSImageView()
    private let spinner = NSProgressIndicator()
    private let placeholder = PhotoMark()
    private let photo = NSImageView()
    private let retry = PagePresentationButton(size: .small)
    private var declaration: PluginPageImage?
    private var background: NSColor = .clear
    private var pictureSize = NSSize.zero

    override init() {
        super.init()
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        picture.imageScaling = .scaleAxesIndependently
        photo.image = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
        photo.contentTintColor = .secondaryLabelColor
        placeholder.addSubview(photo)
        placeholder.setAccessibilityRole(.image)
        placeholder.setAccessibilityLabel(photo.image?.accessibilityDescription?.localizedCapitalized)
        placeholder.setAccessibilityChildren([])
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = false
        spinner.isHidden = true
        retry.title = localized("Try Again")
        for view in [picture, spinner] {
            view.setAccessibilityElement(false)
            addSubview(view)
        }
        addSubview(placeholder)
        addSubview(retry)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ image: PluginPageImage, state: PageImageState, retry: @escaping () -> Void) {
        declaration = image
        background = image.style?.background?.nsColor ?? HostStyle.faded(.secondaryLabelColor, 0.08)
        layer?.cornerRadius = CGFloat(image.style?.cornerRadius ?? 0)
        var failure: String?
        switch state {
        case .loading:
            if spinner.isHidden { spinner.startAnimation(nil) }
            spinner.isHidden = false
            picture.isHidden = true
        case .loaded(let loaded):
            spinner.stopAnimation(nil)
            spinner.isHidden = true
            picture.isHidden = false
            pictureSize = NSSize(width: loaded.width, height: loaded.height)
            if picture.image?.cgImage(forProposedRect: nil, context: nil, hints: nil) !== loaded {
                picture.image = NSImage(cgImage: loaded, size: pictureSize)
            }
        case .failed(let message):
            spinner.stopAnimation(nil)
            spinner.isHidden = true
            picture.isHidden = true
            failure = message
        }
        placeholder.isHidden = failure == nil
        self.retry.isHidden = failure == nil
        self.retry.onPress = retry
        self.retry.setAccessibilityHelp(failure)
        self.retry.setAccessibilityLabel(localized("Try loading \(image.label) again"))
        setAccessibilityLabel(failure.map { "\(image.label), \($0)" } ?? image.label)
        setAccessibilityRole(failure == nil ? .image : .group)
        spinner.setAccessibilityElement(!spinner.isHidden)
        if failure != nil {
            setAccessibilityChildren([placeholder, self.retry])
        } else {
            setAccessibilityChildren(spinner.isHidden ? [] : [spinner])
        }
        refreshLayerColors()
        invalidatePageLayout()
    }

    override func updateLayerColors() { layer?.backgroundColor = background.cgColor }

    override func size(forWidth width: CGFloat) -> NSSize {
        .init(width: CGFloat(declaration?.width ?? 0), height: CGFloat(declaration?.height ?? 0))
    }

    override func accessibilityFrame() -> NSRect {
        let rect = picture.isHidden ? bounds : bounds.union(picture.frame)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }

    override func layout() {
        super.layout()
        if !picture.isHidden, pictureSize.width > 0, pictureSize.height > 0 {
            let sx = bounds.width / pictureSize.width, sy = bounds.height / pictureSize.height
            let scale = declaration?.fit == .fill ? max(sx, sy) : min(sx, sy)
            centre(picture, size: .init(width: pictureSize.width * scale, height: pictureSize.height * scale), y: bounds.midY)
        }
        if !spinner.isHidden { centre(spinner, size: .init(width: 16, height: 16), y: bounds.midY) }
        if !retry.isHidden {
            let size = retry.intrinsicContentSize
            let iconSize = NSSize(width: 19, height: 14)
            let top = (bounds.height - iconSize.height - 4 - size.height) / 2
            centre(placeholder, size: iconSize, y: top + iconSize.height / 2)
            photo.frame = placeholder.bounds
            centre(retry, size: size, y: top + iconSize.height + 4 + size.height / 2)
        }
    }

    private final class PhotoMark: PageLayoutView {
        override func accessibilityFrame() -> NSRect {
            let glyph = bounds.insetBy(dx: 2, dy: 1)
            return window.map { $0.convertToScreen(convert(glyph, to: nil)) } ?? .zero
        }
    }

    private func centre(_ view: NSView, size: NSSize, y: CGFloat) {
        place(view, x: (bounds.width - size.width) / 2, y: y - size.height / 2, size: size)
    }
}
