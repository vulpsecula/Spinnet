import AppKit

/// A Settings page on the stage, as the SwiftUI pages lay themselves out:
/// a vertical scroll view with the Host's overlay scroller, its column a
/// fixed width centred on the stage, inset above and below, and the whole
/// read to VoiceOver as the "<page title> Page Content" container the
/// shell's page host gives a SwiftUI page.
final class SettingsPageScrollView: HostView {
    private let scrollView: PageScrollView
    private let document = HostView()
    private let column: NSView
    private let width: CGFloat
    private let top: CGFloat
    private let bottom: CGFloat
    private var columnLeading: NSLayoutConstraint!

    init(page: SettingsPage, column: NSView, width: CGFloat, top: CGFloat, bottom: CGFloat) {
        scrollView = PageScrollView(minimumContentWidth: width)
        self.column = column
        self.width = width
        self.top = top
        self.bottom = bottom
        super.init()
        setAccessibilityElement(false)
        document.setAccessibilityElement(false)
        scrollView.setAccessibilityLabel(localized("\(page.title) Page Content"))
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.documentView = document
        addSubview(scrollView)
        installScroller()

        column.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(column)
        columnLeading = column.leadingAnchor.constraint(equalTo: document.leadingAnchor)
        let hug = column.heightAnchor.constraint(equalToConstant: 0)
        hug.priority = .fittingSizeCompression
        NSLayoutConstraint.activate([
            hug, columnLeading,
            column.topAnchor.constraint(equalTo: document.topAnchor, constant: top),
            column.widthAnchor.constraint(equalToConstant: width)
        ])

        column.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(columnFrameChanged),
                                               name: NSView.frameDidChangeNotification, object: column)
        NotificationCenter.default.addObserver(self, selector: #selector(installScroller),
                                               name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        columnLeading.constant = pixelRounded((scrollView.contentView.frame.width - width) / 2)
        sizeDocument()
    }

    /// Scrolls so that `view`, inside the column, is at the top.
    func scroll(toTop view: NSView) {
        guard view === column || view.isDescendant(of: column) else { return }
        layoutSubtreeIfNeeded()
        let clip = scrollView.contentView
        let target = view.convert(view.bounds, to: document).minY
        let proposed = NSRect(x: 0, y: target, width: clip.bounds.width, height: clip.bounds.height)
        clip.scroll(to: clip.constrainBoundsRect(proposed).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    @objc private func columnFrameChanged() { sizeDocument() }

    private func sizeDocument() {
        let size = NSSize(width: scrollView.contentView.frame.width, height: top + column.frame.height + bottom)
        if document.frame.size != size { document.setFrameSize(size) }
    }

    @objc private func installScroller() {
        if !(scrollView.verticalScroller is HostScroller) { scrollView.verticalScroller = HostScroller() }
        if !scrollView.hasVerticalScroller { scrollView.hasVerticalScroller = true }
        if scrollView.hasHorizontalScroller { scrollView.hasHorizontalScroller = false }
        if scrollView.scrollerStyle != .overlay { scrollView.scrollerStyle = .overlay }
        if !scrollView.autohidesScrollers { scrollView.autohidesScrollers = true }
    }
}

/// A vertical SwiftUI ScrollView clips the document vertically and lets an
/// oversized column bleed past the sides of its frame.
private final class PageScrollView: NSScrollView {
    private let minimumContentWidth: CGFloat

    init(minimumContentWidth: CGFloat) {
        self.minimumContentWidth = minimumContentWidth
        super.init(frame: .zero)
        clipsToBounds = false
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func tile() {
        super.tile()
        let viewport = contentView.frame
        if viewport.width < minimumContentWidth {
            contentView.frame = NSRect(x: viewport.minX + pixelRounded((viewport.width - minimumContentWidth) / 2),
                                       y: viewport.minY, width: minimumContentWidth, height: viewport.height)
        }
    }
}
