import AppKit
import SpinnetCore

/// A page's picture, after the Icons in Views board. Its frame is kept
/// while it loads, with a turning dashed circle over "Loading", and after a
/// failure, tinted red with a broken-picture glyph over the reason and Try
/// Again.
final class PageImageComponentView: PageLayoutView {
    private let picture = NSImageView()
    let spinner = HostIconView(.circleDashed, size: 20, color: PluginUIStyle.List.secondary)
    let loadingLabel = HostLabel(localized("Loading"), style: HostTextStyle(size: 12), color: PluginUIStyle.List.secondary)
    private let placeholder = PhotoMark()
    private let photo = HostIconView(.imageBroken, size: 18, color: PluginUIStyle.Progress.failedText)
    let reason = HostLabel(style: HostTextStyle(size: 12), color: PluginUIStyle.Progress.failedText)
    let retry = PluginActionButton(title: localized("Try Again"), compact: true)
    private var failed = false
    private var declaration: PluginPageImage?
    private var background: NSColor = .clear
    private var pictureSize = NSSize.zero

    override init() {
        super.init()
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        picture.imageScaling = .scaleAxesIndependently
        placeholder.addSubview(photo)
        placeholder.setAccessibilityRole(.image)
        placeholder.setAccessibilityLabel(NSImage(systemSymbolName: "photo", accessibilityDescription: nil)?
            .accessibilityDescription?.localizedCapitalized)
        placeholder.setAccessibilityChildren([])
        spinner.isHidden = true
        spinner.setAccessibilityRole(.busyIndicator)
        spinner.setAccessibilityLabel(localized("Loading"))
        loadingLabel.isHidden = true
        loadingLabel.accessibilityKind = .hidden
        reason.accessibilityKind = .hidden
        reason.lineLimit = 2
        reason.alignment = .center
        retry.refusesFirstResponder = true
        for view in [loadingLabel, reason] as [NSView] { addSubview(view) }
        for view in [picture, spinner] as [NSView] {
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
        let declared = image.style?.background?.nsColor
        layer?.cornerRadius = CGFloat(image.style?.cornerRadius ?? 0)
        var failure: String?
        switch state {
        case .loading:
            if spinner.isHidden, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                spinner.spin(period: 2, forKey: "loading")
            }
            spinner.isHidden = false
            picture.isHidden = true
        case .loaded(let loaded):
            spinner.stopTurning(forKey: "loading")
            spinner.isHidden = true
            picture.isHidden = false
            pictureSize = NSSize(width: loaded.width, height: loaded.height)
            if picture.image?.cgImage(forProposedRect: nil, context: nil, hints: nil) !== loaded {
                picture.image = NSImage(cgImage: loaded, size: pictureSize)
            }
        case .failed(let message):
            spinner.stopTurning(forKey: "loading")
            spinner.isHidden = true
            picture.isHidden = true
            failure = message
        }
        failed = failure != nil
        loadingLabel.isHidden = spinner.isHidden
        reason.text = failure ?? ""
        reason.isHidden = failure == nil
        background = declared ?? (failed ? HostStyle.faded(PluginUIStyle.Progress.failed, 0.08)
            : PluginUIStyle.Grid.tile)
        placeholder.isHidden = failure == nil
        self.retry.isHidden = failure == nil
        self.retry.actionHandler = retry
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
        let inner = max(1, bounds.width - 12)
        if !spinner.isHidden {
            let side = spinner.size, text = loadingLabel.size(forWidth: inner)
            let top = (bounds.height - side - 4 - text.height) / 2
            centre(spinner, size: .init(width: side, height: side), y: top + side / 2)
            centre(loadingLabel, size: text, y: top + side + 4 + text.height / 2)
        }
        if !retry.isHidden {
            let size = retry.intrinsicContentSize
            let iconSize = NSSize(width: photo.size, height: photo.size)
            let text = reason.size(forWidth: inner)
            let top = (bounds.height - iconSize.height - 4 - text.height - 4 - size.height) / 2
            centre(placeholder, size: iconSize, y: top + iconSize.height / 2)
            photo.frame = placeholder.bounds
            centre(reason, size: text, y: top + iconSize.height + 4 + text.height / 2)
            centre(retry, size: size, y: top + iconSize.height + 4 + text.height + 4 + size.height / 2)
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
