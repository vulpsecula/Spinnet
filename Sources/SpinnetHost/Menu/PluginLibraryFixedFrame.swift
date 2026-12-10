import AppKit

final class PluginLibraryFixedFrame: PluginLibraryLayout {
    private let content: NSView
    private let size: NSSize
    var contentOffsetY: CGFloat = 0
    var composesCentering = false

    init(_ content: NSView, width: CGFloat, height: CGFloat) {
        self.content = content
        size = NSSize(width: width, height: height)
        super.init()
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func measure(width: CGFloat) -> NSSize { size }

    /// The fixed frame and its symbol share a centring offset. When both
    /// centres fall between pixels, round the outer frame toward the top
    /// so the symbol does not take a second half-pixel shift.
    func centeredTop(_ offset: CGFloat, rounding: FloatingPointRoundingRule, width: CGFloat) -> CGFloat {
        guard composesCentering else { return pixelRounded(offset, rounding) }
        let inset = (size.height - content.librarySize(width: width).height) / 2
        return pixelRounded(offset, inset == pixelRounded(inset) ? rounding : .down)
    }

    override func placeContent() {
        let contentSize = composesCentering ? content.librarySize() : content.librarySize(width: bounds.width)
        let left = (bounds.width - contentSize.width) / 2
        let x = composesCentering && left < 0 ? -pixelRounded(-left, .toNearestOrEven) : left
        place(content, x: x, y: (bounds.height - contentSize.height) / 2 + contentOffsetY,
              width: contentSize.width, height: contentSize.height)
    }
}
