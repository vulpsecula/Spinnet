import AppKit
import CoreMedia
import ScreenCaptureKit
import SpinnetCore
import SpinnetWindowing

/// The capture runs while the picture is hidden too, at a low rate to save
/// power, so that the picture is ready the moment something covers the window.
/// The rate is as low while the window does not change: with several windows
/// captured, macOS goes on sending each again, unchanged, as often as it may.
final class CapturedWindowPicture: NSObject, PinnedWindowPicture, SCStreamOutput, SCStreamDelegate {
    private static let startTimeout: TimeInterval = 3
    private static let shownRate: CMTimeScale = 60
    private static let restingRate: CMTimeScale = 10
    /// Not quite clear: the window server then keeps the panel drawn, and
    /// showing it takes no more than the next frame.
    private static let hiddenAlpha: CGFloat = 0.01

    var onStop: (() -> Void)?
    private let panel: PinnedWindowPanel
    private var stream: SCStream!
    private var size: CGSize
    private var isShown = false
    private var isResting = false
    private var shadowSize: CGSize?
    private let output = DispatchQueue(label: "com.vulpsecula.Spinnet.pinned-window-picture")
    /// Used only on `output`.
    private var frames = CapturedFrames()

    init(of target: PinnedWindowTarget) throws {
        size = target.frame.size
        panel = Thread.isMainThread ? PinnedWindowPanel() : DispatchQueue.main.sync { PinnedWindowPanel() }
        panel.alphaValue = Self.hiddenAlpha
        super.init()
        let window = try Self.wait { done in
            SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) { content, _ in
                done(content?.windows.first { $0.windowID == target.windowID })
            }
        }
        stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window),
                          configuration: configuration, delegate: self)
        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: output)
        } catch {
            throw Self.failure
        }
        let _: Bool = try Self.wait { done in stream.startCapture { done($0 == nil ? true : nil) } }
    }

    var windowID: CGWindowID { CGWindowID(max(0, panel.windowNumber)) }

    func show(at frame: CGRect, openings: [CGRect], takesClicks: Bool, onClick: @escaping () -> Void) {
        panel.onClick = onClick
        panel.openings = openings.map {
            CGRect(x: $0.minX - frame.minX, y: frame.maxY - $0.maxY, width: $0.width, height: $0.height).insetBy(dx: -1, dy: -1)
        }
        // While nothing covers the window, its own shadow is there.
        if panel.hasShadow != takesClicks {
            panel.hasShadow = takesClicks
            shadowSize = nil
        }
        if panel.requestedIgnoresMouseEvents == takesClicks { panel.ignoresMouseEvents = !takesClicks }
        move(to: frame, isShown: true)
        updateShadow()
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
        size = frame.size
        if isShown != self.isShown {
            self.isShown = isShown
            isResting = false
            output.async { [weak self] in self?.frames.stayAwake(at: ProcessInfo.processInfo.systemUptime) }
            panel.alphaValue = isShown ? 1 : Self.hiddenAlpha
            // Input waits for this in `InputTap`, so it cannot be left to the
            // end of the run loop's turn.
            CATransaction.flush()
        }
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
        panel.alphaValue = Self.hiddenAlpha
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
        let now = ProcessInfo.processInfo.systemUptime
        if frames.startsResting(at: now) { DispatchQueue.main.async { [weak self] in self?.setResting(true) } }
        guard let status = attachments?.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
              let image = sampleBuffer.imageBuffer,
              let surface = CVPixelBufferGetIOSurface(image)?.takeUnretainedValue() else { return }
        let news = frames.receive(image, at: now)
        guard news != .unchanged else { return }
        DispatchQueue.main.async { [weak self] in
            self?.draw(surface)
            if news == .new { self?.setResting(false) }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in self?.onStop?() }
    }

    private func setResting(_ isResting: Bool) {
        guard isResting != self.isResting else { return }
        self.isResting = isResting
        if isShown { stream.updateConfiguration(configuration) }
    }

    private func draw(_ surface: IOSurfaceRef) {
        panel.picture.contents = surface
        updateShadow()
    }

    /// The window server makes the shadow from what the panel shows.
    private func updateShadow() {
        guard panel.isVisible, shadowSize != size else { return }
        shadowSize = size
        panel.invalidateShadow()
    }

    private var configuration: SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        configuration.width = max(1, Int(size.width * scale))
        configuration.height = max(1, Int(size.height * scale))
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: isShown && !isResting ? Self.shownRate : Self.restingRate)
        // Some frames stay in use here: the last two and the one on screen.
        configuration.queueDepth = 6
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

/// Tells which frames of a window to draw, and when it has stopped changing.
struct CapturedFrames {
    enum News { case unchanged, returning, new }

    /// Longer than a second, so that a clock does not switch the rate up and
    /// down.
    static let timeBeforeResting: TimeInterval = 2

    private var latest: CVPixelBuffer?
    private var beforeLatest: CVPixelBuffer?
    private var lastChange: TimeInterval = 0
    private var isResting = false

    mutating func receive(_ frame: CVPixelBuffer, at now: TimeInterval) -> News {
        // Drawing the picture makes macOS send the window again, unchanged.
        // Drawn too, that would go on without end.
        if let latest, Self.isSame(frame, latest) { return .unchanged }
        // macOS renders an unchanged window in two slightly different ways, and
        // a cursor blinks: such a frame is drawn, but needs no higher rate.
        let isReturning = beforeLatest.map { Self.isSame(frame, $0) } ?? false
        (beforeLatest, latest) = (latest, frame)
        guard !isReturning else { return .returning }
        stayAwake(at: now)
        return .new
    }

    mutating func stayAwake(at now: TimeInterval) {
        lastChange = now
        isResting = false
    }

    /// `true` once, when nothing new has come for a while.
    mutating func startsResting(at now: TimeInterval) -> Bool {
        guard !isResting, now - lastChange > Self.timeBeforeResting else { return false }
        isResting = true
        return true
    }

    static func isSame(_ one: CVPixelBuffer, _ other: CVPixelBuffer) -> Bool {
        let width = CVPixelBufferGetWidth(one), height = CVPixelBufferGetHeight(one)
        guard width == CVPixelBufferGetWidth(other), height == CVPixelBufferGetHeight(other),
              CVPixelBufferLockBaseAddress(one, .readOnly) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(one, .readOnly) }
        guard CVPixelBufferLockBaseAddress(other, .readOnly) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(other, .readOnly) }
        guard let first = CVPixelBufferGetBaseAddress(one), let second = CVPixelBufferGetBaseAddress(other) else { return false }
        let firstStride = CVPixelBufferGetBytesPerRow(one), secondStride = CVPixelBufferGetBytesPerRow(other)
        // The bytes after a row are no part of the picture.
        return (0..<height).allSatisfy { memcmp(first + $0 * firstStride, second + $0 * secondStride, width * 4) == 0 }
    }
}

private final class PinnedWindowPanel: HostPanel {
    var onClick: (() -> Void)?
    let picture = CALayer()
    var openings: [CGRect] = [] {
        didSet {
            guard openings != oldValue else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let path = CGMutablePath()
            path.addRect(CGRect(x: 0, y: 0, width: 100_000, height: 100_000))
            for opening in openings {
                path.addRoundedRect(in: opening, cornerWidth: opening.height / 2, cornerHeight: opening.height / 2)
            }
            let mask = CAShapeLayer()
            mask.path = path
            mask.fillRule = .evenOdd
            picture.mask = openings.isEmpty ? nil : mask
            CATransaction.commit()
        }
    }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .floating
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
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
