import AppKit
import SwiftUI

/// Gives the SwiftUI scroll view around it the Host's scroller. Place it
/// in the scrolled content's background.
private struct HostScrollerInstaller: NSViewRepresentable {
    func makeNSView(context: Context) -> InstallerView { InstallerView() }
    func updateNSView(_ view: InstallerView, context: Context) { view.install() }

    final class InstallerView: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            install()
            if observer == nil {
                // The system's scroll bar setting changes the style back.
                observer = NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                                                                  object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.install() }
                }
            }
        }

        deinit { observer.map(NotificationCenter.default.removeObserver) }

        func install() {
            guard let scrollView = enclosingScrollView else { return }
            // Each setter retiles the scroll view, which lays SwiftUI out
            // again and calls this again: set only what differs.
            if !(scrollView.verticalScroller is HostScroller) {
                scrollView.verticalScroller = HostScroller()
            }
            if !scrollView.hasVerticalScroller { scrollView.hasVerticalScroller = true }
            if scrollView.hasHorizontalScroller { scrollView.hasHorizontalScroller = false }
            if scrollView.scrollerStyle != .overlay { scrollView.scrollerStyle = .overlay }
            if !scrollView.autohidesScrollers { scrollView.autohidesScrollers = true }
        }
    }
}

extension View {
    /// Shows the Host's overlay scroller on the enclosing scroll view while
    /// it scrolls. Apply to the scroll view's content.
    func hostScroller() -> some View {
        background(HostScrollerInstaller().frame(width: 0, height: 0))
    }
}

/// The content of a Host scroll view: laid out as `ScrollView` lays out its
/// content, with the Host's scroller installed.
struct HostScrolled<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack { content() }.hostScroller()
    }
}
