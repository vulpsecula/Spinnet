import AppKit
import CoreMedia
import ScreenCaptureKit
import SpinnetCore
import SpinnetWindowing

/// The capture runs while the picture is hidden too, at a low rate, so that the
/// picture is ready the moment another App comes to the front.
final class CapturedWindowPicture: NSObject, PinnedWindowPicture, SCStreamOutput, SCStreamDelegate {
    private static let startTimeout: TimeInterval = 3
    private static let shownRate: CMTimeScale = 60
    private static let hiddenRate: CMTimeScale = 10

    var onStop: (() -> Void)?
    private let panel: PinnedWindowPanel
    private var stream: SCStream!
    private var size: CGSize
    private var isShown = false
    private var shadowSize: CGSize?

    init(of target: PinnedWindowTarget) throws {
        size = target.frame.size
        panel = Thread.isMainThread ? PinnedWindowPanel() : DispatchQueue.main.sync { PinnedWindowPanel() }
        super.init()
        let window = try Self.wait { done in
            SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) { content, _ in
                done(content?.windows.first { $0.windowID == target.windowID })
            }
        }
        stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window),
                          configuration: configuration, delegate: self)
        do {
            try stream.addStreamOutput(self, type: .screen,
                                       sampleHandlerQueue: DispatchQueue(label: "com.vulpsecula.Spinnet.pinned-window-picture"))
        } catch {
            throw Self.failure
        }
        let _: Bool = try Self.wait { done in stream.startCapture { done($0 == nil ? true : nil) } }
    }

    var windowID: CGWindowID { CGWindowID(max(0, panel.windowNumber)) }

    func show(at frame: CGRect, takesClicks: Bool, onClick: @escaping () -> Void) {
        panel.onClick = onClick
        if panel.requestedIgnoresMouseEvents == takesClicks { panel.ignoresMouseEvents = !takesClicks }
        move(to: frame, isShown: true)
    }

    func standBy(at frame: CGRect) {
        if !panel.requestedIgnoresMouseEvents { panel.ignoresMouseEvents = true }
        move(to: frame, isShown: false)
        if !panel.isVisible || panel.level != .floating { raise() }
    }

    private func move(to frame: CGRect, isShown: Bool) {
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        let target = NSRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
        if panel.frame != target { panel.setFrame(target, display: true) }
        guard isShown != self.isShown || frame.size != size else { return }
        self.isShown = isShown
        size = frame.size
        panel.alphaValue = isShown ? 1 : 0
        // A click waits for this in `LeftClickTap`, so it cannot be left to
        // the end of the run loop's turn.
        CATransaction.flush()
        stream.updateConfiguration(configuration)
    }

    func raise() {
        panel.level = .floating
        panel.orderFrontRegardless()
    }

    func place(below windowID: CGWindowID) {
        panel.level = .normal
        panel.order(.below, relativeTo: Int(windowID))
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        guard isShown else { return }
        isShown = false
        panel.alphaValue = 0
        stream.updateConfiguration(configuration)
    }

    func stop() {
        onStop = nil
        isShown = false
        panel.close()
        stream.stopCapture()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
        guard let status = attachments?.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
              let image = sampleBuffer.imageBuffer,
              let surface = CVPixelBufferGetIOSurface(image)?.takeUnretainedValue() else { return }
        DispatchQueue.main.async { [weak self] in self?.draw(surface) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in self?.onStop?() }
    }

    private func draw(_ surface: IOSurfaceRef) {
        panel.picture.contents = surface
        // The window server makes the shadow from what the panel shows.
        guard panel.isVisible, shadowSize != size else { return }
        shadowSize = size
        panel.invalidateShadow()
    }

    private var configuration: SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        configuration.width = max(1, Int(size.width * scale))
        configuration.height = max(1, Int(size.height * scale))
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: isShown ? Self.shownRate : Self.hiddenRate)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = false
        if #available(macOS 14, *) { configuration.ignoreShadowsSingleWindow = true }
        // A sheet or pop-up reaching past the window would shrink the picture.
        if #available(macOS 14.2, *) { configuration.includeChildWindows = false }
        return configuration
    }

    private static let failure = PluginHostServiceError.failed("The focused window cannot be captured")

    private static func wait<Value>(_ start: (@escaping (Value?) -> Void) -> Void) throws -> Value {
        let finished = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var answer: Value?
        start { value in
            lock.withLock { answer = value }
            finished.signal()
        }
        guard finished.wait(timeout: .now() + startTimeout) == .success, let value = lock.withLock({ answer }) else {
            throw failure
        }
        return value
    }
}

private final class PinnedWindowPanel: HostPanel {
    var onClick: (() -> Void)?
    let picture = CALayer()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .floating
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        alphaValue = 0
        let view = PinnedWindowPictureView()
        view.layer = picture
        view.wantsLayer = true
        picture.contentsGravity = .resize
        picture.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()] // Not localized: layer properties
        contentView = view
        setAccessibilityElement(false)
    }
}

private final class PinnedWindowPictureView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { (window as? PinnedWindowPanel)?.onClick?() }
}
