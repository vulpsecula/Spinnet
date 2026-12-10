import AppKit

final class PluginUpdateReviewSheetViewController: HostViewController {
    private let confirmation: PluginUpdatesModel.Confirmation
    private let onDecline: () -> Void
    private let onUpdate: () -> Void

    init(confirmation: PluginUpdatesModel.Confirmation, onDecline: @escaping () -> Void, onUpdate: @escaping () -> Void) {
        self.confirmation = confirmation
        self.onDecline = onDecline
        self.onUpdate = onUpdate
        super.init(nibName: nil, bundle: nil)
        title = localized("Review Plugin Updates")
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        let scroll = PluginLibraryScrollView(hostScroller: false)
        scroll.list.setViews(confirmation.items.map(PluginUpdateReviewRowView.init), spacing: 16)
        let decline = GeneralSettingsButton(title: localized("Not Now"), label: localized("Not Now"), action: onDecline)
        decline.keyEquivalent = "\r"
        decline.keyEquivalentModifierMask = []
        let count = confirmation.items.count
        let title = count == 1 ? localized("Update") : localized("Update \(count) Plugins")
        let update = GeneralSettingsButton(title: title, label: title, action: onUpdate)
        let actions = PluginLibraryLine([decline, NSView(), update], spacing: 8, flexible: 1)
        let size = NSSize(width: 600, height: 420)
        let root = PluginLibraryReviewSheetLayout(size: size, heading: [
            HostLabel.librarySystem(localized("Review Plugin Updates"), size: 17, weight: .semibold)
        ], scroll: scroll, footer: [], actions: actions)
        view = root
        preferredContentSize = size
    }
}

/// Layout shared by the two review sheets with a scrolling disclosure.
final class PluginLibraryReviewSheetLayout: PluginLibraryLayout {
    private let heading = PluginLibraryStack()
    private let footer = PluginLibraryStack()
    private let scroll: PluginLibraryScrollView
    private let size: NSSize

    init(size: NSSize, heading: [NSView], scroll: PluginLibraryScrollView, footer: [NSView], actions: NSView) {
        self.size = size
        self.scroll = scroll
        super.init()
        frame.size = size
        self.heading.setViews(heading, spacing: 16)
        self.footer.alignment = .fill
        self.footer.setViews(footer + [actions], spacing: 16)
        [self.heading, scroll, self.footer].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func measure(width: CGFloat) -> NSSize { size }

    override func placeContent() {
        let width = bounds.width - 48
        let top = heading.measure(width: width).height
        let bottom = footer.measure(width: width).height
        let scrollHeight = max(0, bounds.height - 48 - top - bottom - 32)
        place(heading, x: 24, y: 24, width: width, height: top)
        // The title's system style is half a point taller than its glyph
        // lines, rounded up to the pixel grid: 1 pt at 1x, 0.5 pt at 2x.
        let titleExtra = pixelRounded(0.5, .up)
        place(scroll, x: 24, y: 24 + top + 16 + titleExtra, width: width, height: scrollHeight - titleExtra)
        scroll.layoutList()
        place(footer, x: 24, y: bounds.height - 24 - bottom, width: width, height: bottom)
    }
}
