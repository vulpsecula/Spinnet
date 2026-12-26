import AppKit

enum PluginCommandOutputView {
    private static var outputFont: NSFont { .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular) }

    static func makeOutputView() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.contentView = OutputClipView()
        scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true
        scroll.scrollerStyle = .legacy
        scroll.autohidesScrollers = true; scroll.borderType = .noBorder
        // The clip view draws the fill: AppKit owns a scroll view's layer and
        // drops a background colour set on it.
        scroll.backgroundColor = PluginUIStyle.codeFill
        scroll.drawsBackground = true
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = PluginUIStyle.surfaceRadius
        scroll.layer?.cornerCurve = .continuous
        scroll.layer?.masksToBounds = true
        let view = NSTextView(frame: scroll.contentView.bounds)
        view.isEditable = false; view.isSelectable = true; view.isRichText = false
        view.isAutomaticLinkDetectionEnabled = false
        view.font = outputFont
        view.usesFontPanel = false
        view.textColor = .textColor; view.drawsBackground = false
        view.textContainerInset = NSSize(width: PluginUIStyle.surfacePadding, height: PluginUIStyle.surfacePadding)
        view.textContainer?.lineFragmentPadding = 0
        view.isVerticallyResizable = true; view.isHorizontallyResizable = true
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.containerSize = view.maxSize
        view.textContainer?.widthTracksTextView = false
        view.setAccessibilityLabel(localized("Command output"))
        scroll.documentView = view
        return scroll
    }

    static func updateOutput(_ text: String, in scroll: NSScrollView) {
        guard let view = scroll.documentView as? NSTextView else { return }
        let selection = view.selectedRange(), origin = scroll.contentView.bounds.origin
        let followsTail = selection.length == 0 && (view.string.isEmpty || scroll.documentVisibleRect.maxY >= view.bounds.maxY - 8)
        if view.string != text {
            view.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: [.font: view.font ?? outputFont, .foregroundColor: view.textColor ?? NSColor.textColor]))
        }
        if let container = view.textContainer { view.layoutManager?.ensureLayout(for: container) }
        if let container = view.textContainer, let layout = view.layoutManager {
            let used = layout.usedRect(for: container)
            view.setFrameSize(NSSize(width: max(scroll.contentSize.width, used.maxX + 16), height: max(scroll.contentSize.height, used.maxY + 16)))
        }
        view.setSelectedRange(NSRange(location: min(selection.location, view.string.utf16.count), length: min(selection.length, max(0, view.string.utf16.count - selection.location))))
        // Follow new rows vertically; scrolling the insertion point into view
        // also jumps horizontally to the end of a long progress bar.
        let maximumX = max(0, view.frame.width - scroll.contentSize.width)
        let maximumY = max(0, view.frame.height - scroll.contentSize.height)
        let target = NSPoint(x: min(max(0, origin.x), maximumX),
            y: followsTail ? maximumY : min(max(0, origin.y), maximumY))
        scroll.contentView.scroll(to: target)
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}

/// A command output's clip view: it draws the code fill without claiming to
/// be opaque, which would composite the translucent fill onto black.
final class OutputClipView: NSClipView {
    override var isOpaque: Bool { false }
}
