import AppKit

/// Places a window's Close, Minimise and Zoom buttons inside its content,
/// for windows drawn without a title bar (#115): the Settings window puts
/// them on its sidebar card. AppKit lays the title bar out again on resize,
/// full screen and key changes, so the placement is reapplied after each.
@MainActor
final class InsetWindowButtons {
    private weak var window: NSWindow?
    /// The centre of the Close button, from the window's top-left corner.
    let firstCenter: CGPoint
    /// The distance between two button centres.
    let spacing: CGFloat
    private var observers: [NSObjectProtocol] = []
    private var watchedViews: Set<ObjectIdentifier> = []
    private var isApplying = false

    init(window: NSWindow, firstCenter: CGPoint, spacing: CGFloat = 20) {
        self.window = window
        self.firstCenter = firstCenter
        self.spacing = spacing
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.styleMask.insert(.fullSizeContentView)
        let names: [Notification.Name] = [
            NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
            NSWindow.didExitFullScreenNotification, NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification, NSWindow.didChangeScreenNotification
        ]
        for name in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.apply() }
            })
        }
        apply()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// The buttons in order; nil while AppKit has not made them.
    private var buttons: [NSButton] {
        guard let window else { return [] }
        return [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
    }

    /// AppKit lays the title bar out again on its own schedule; whenever
    /// its container or bar view moves, the buttons go back in place.
    private func watch(_ view: NSView) {
        guard watchedViews.insert(ObjectIdentifier(view)).inserted else { return }
        view.postsFrameChangedNotifications = true
        observers.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: view,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleApply() }
        })
    }

    private var applyScheduled = false

    /// Applies once AppKit has finished its own title bar layout pass.
    private func scheduleApply() {
        guard !isApplying, !applyScheduled else { return }
        applyScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.applyScheduled = false
            self.apply()
        }
    }

    func apply() {
        guard !isApplying, let window, !window.styleMask.contains(.fullScreen),
              let container = buttons.first?.superview?.superview else { return }
        isApplying = true
        defer { isApplying = false }
        watch(container)
        buttons.forEach(watch)
        // The title bar container grows to hold the buttons at their new
        // height; it stays transparent, so the content shows through.
        let height = (firstCenter.y * 2).rounded()
        var frame = container.frame
        frame.size.height = height
        frame.origin.y = window.frame.height - height
        container.frame = frame
        buttons.first?.superview?.frame = container.bounds
        for (index, button) in buttons.enumerated() {
            let size = button.frame.size
            let center = CGPoint(x: firstCenter.x + CGFloat(index) * spacing, y: height - firstCenter.y)
            let origin = CGPoint(x: (center.x - size.width / 2).rounded(), y: (center.y - size.height / 2).rounded())
            let local = button.superview.map { $0.convert(origin, from: container) } ?? origin
            button.setFrameOrigin(local)
        }
    }
}
