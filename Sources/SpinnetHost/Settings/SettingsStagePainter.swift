import AppKit
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Paints the Settings stage still: the first frame of the stage's video
/// (`StageVideo`), filled into the stage as the video is, darkened for Dark
/// and paler for the content pages, or blurred and saturated for the glass
/// over it. The stage and its glass come from the same pixels, so the blur
/// behind a panel is exactly the stage it covers.
enum SettingsStagePainter {
    private struct Key: Hashable { let width: Int, height: Int, scale: Int, dark: Bool, soft: Bool, blur: Int }
    @MainActor private static var cache: [Key: CGImage] = [:]
    /// Browsers blur and saturate in sRGB, not in linear light; working in
    /// sRGB keeps the blurred light as saturated as the boards'.
    private static let context = CIContext(options: [.useSoftwareRenderer: false,
                                                     .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])

    /// The stage at `size` points, or blurred by `blur` and saturated by
    /// `saturation` for the glass that sits over it. `soft` is the content
    /// pages' stage: the same light, paler.
    @MainActor
    static func image(size: CGSize, scale: CGFloat, dark: Bool, soft: Bool = false, blur: CGFloat = 0,
                      saturation: CGFloat = 1) -> CGImage? {
        guard size.width >= 1, size.height >= 1 else { return nil }
        let key = Key(width: Int(size.width.rounded()), height: Int(size.height.rounded()), scale: Int(scale * 10),
                      dark: dark, soft: soft, blur: Int(blur * 10 + saturation * 1000))
        if let cached = cache[key] { return cached }
        guard let base = paint(size: size, scale: scale, dark: dark, soft: soft) else { return nil }
        var result = base
        if blur > 0 || saturation != 1 {
            var image = CIImage(cgImage: base).clampedToExtent()
            if blur > 0 {
                let filter = CIFilter.gaussianBlur()
                filter.inputImage = image
                filter.radius = Float(blur * scale)
                image = filter.outputImage ?? image
            }
            if saturation != 1 {
                let filter = CIFilter.colorControls()
                filter.inputImage = image
                filter.saturation = Float(saturation)
                image = filter.outputImage ?? image
            }
            result = context.createCGImage(image, from: CGRect(x: 0, y: 0, width: base.width, height: base.height)) ?? base
        }
        if cache.count > 16 { cache.removeAll() }
        cache[key] = result
        return result
    }

    /// The veil over the video in Dark: a deep blue, so the light glows
    /// through dimly, as the Dark boards' stage does.
    static func darkVeil(soft: Bool) -> (color: CGColor, opacity: CGFloat) {
        (CGColor(srgbRed: 14 / 255, green: 19 / 255, blue: 34 / 255, alpha: 1), soft ? 0.86 : 0.76)
    }

    /// The content pages' paler light: white over the video in Light.
    static let softVeil: CGFloat = 0.4

    private static func paint(size: CGSize, scale: CGFloat, dark: Bool, soft: Bool) -> CGImage? {
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        ctx.interpolationQuality = .high
        if let poster = StageVideo.poster {
            ctx.draw(poster, in: StageVideo.frame(in: size, picture: CGSize(width: poster.width, height: poster.height)))
        }
        let whole = CGRect(origin: .zero, size: size)
        if dark {
            let veil = darkVeil(soft: soft)
            ctx.setFillColor(veil.color.copy(alpha: veil.opacity) ?? veil.color)
            ctx.fill(whole)
        } else if soft {
            ctx.setFillColor(CGColor(gray: 1, alpha: softVeil))
            ctx.fill(whole)
        }
        return ctx.makeImage()
    }
}

/// The Menu and Appearance stage with its video playing, or the glass over
/// it: every one shows the same player, blurred for glass, so the light
/// seen through a panel is always the light behind it. Core Animation and
/// the video decoder draw it, so the window draws nothing per frame. Still
/// under Reduce Motion and while frozen for snapshots: the video's first
/// frame.
struct FlowingStage: View {
    @Environment(\.displayScale) private var displayScale
    let size: CGSize
    let dark: Bool
    var blur: CGFloat = 0
    var saturation: Double = 1

    /// Holds every flowing stage still, as the boards draw it.
    @MainActor static var isFrozen = false

    var body: some View {
        if FlowingStageLayerView.isStill {
            if let image = SettingsStagePainter.image(size: size, scale: displayScale, dark: dark, blur: blur,
                                                      saturation: CGFloat(saturation)) {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .frame(width: size.width, height: size.height)
            }
        } else {
            FlowingStageRepresentable(stage: .init(size: size, dark: dark, blur: blur, saturation: saturation))
                .frame(width: size.width, height: size.height)
        }
    }
}

private struct FlowingStageRepresentable: NSViewRepresentable {
    let stage: FlowingStageLayerView.Stage

    func makeNSView(context: Context) -> FlowingStageLayerView {
        let view = FlowingStageLayerView()
        view.stage = stage
        return view
    }

    func updateNSView(_ view: FlowingStageLayerView, context: Context) {
        if view.stage != stage { view.stage = stage }
    }
}

/// The flowing stage in layers: the stage's video, darkened for Dark, then
/// blurred and saturated together for glass. Every instance shows the one
/// shared player, placed the same way, so the stage and each glass over it
/// move as one.
final class FlowingStageLayerView: NSView {
    struct Stage: Equatable {
        var size: CGSize
        var dark: Bool
        var blur: CGFloat = 0
        var saturation: Double = 1
    }

    /// Whether stages hold still: frozen for snapshots, or Reduce Motion.
    @MainActor static var isStill: Bool { HostStyle.reduceMotion || FlowingStage.isFrozen }

    var stage: Stage? { didSet { if stage != oldValue { rebuild() } } }
    private let content = CALayer()
    private var stillImage: CGImage?
    private var windowObservers: [NSObjectProtocol] = []
    private var motionObservers: [NSObjectProtocol] = []

    override func draw(_ dirtyRect: NSRect) {
        guard let stillImage, let stage, let context = NSGraphicsContext.current?.cgContext else { return }
        context.interpolationQuality = .high
        context.draw(stillImage, in: CGRect(origin: .zero, size: stage.size))
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerUsesCoreImageFilters = true
        layer?.addSublayer(content)
        setAccessibilityElement(false)
        // Reduce Motion, the system's or Spinnet's, stills the stage at once.
        let rebuildForMotion: (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
        motionObservers = [
            NotificationCenter.default.addObserver(forName: HostStyle.reduceMotionDidChange, object: nil, queue: .main,
                                                   using: rebuildForMotion),
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main,
                using: rebuildForMotion)
        ]
    }

    required init?(coder: NSCoder) { fatalError("FlowingStageLayerView is not decoded from a nib") }

    deinit {
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        NotificationCenter.default.removeObserver(motionObservers[0])
        NSWorkspace.shared.notificationCenter.removeObserver(motionObservers[1])
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        content.frame = bounds
        CATransaction.commit()
    }

    private func rebuild() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {
            CATransaction.commit()
            updatePlayback()
        }
        content.sublayers?.forEach { $0.removeFromSuperlayer() }
        content.filters = nil
        content.frame = bounds
        guard let stage else { return }
        let size = stage.size
        let screenScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        stillImage = nil
        needsDisplay = true
        if Self.isStill {
            // Drawn, not set as layer contents: off-screen renders, as tests
            // and snapshots take, draw a view the way the screen does.
            stillImage = SettingsStagePainter.image(size: size, scale: screenScale, dark: stage.dark, blur: stage.blur,
                                                    saturation: CGFloat(stage.saturation))
            return
        }
        // This view's layer runs y up; the video's frame is placed the same
        // either way up, as it is centred.
        let video = AVPlayerLayer(player: StageVideo.shared.player)
        video.videoGravity = .resize
        video.frame = StageVideo.frame(in: size, picture: StageVideo.pictureSize)
        content.addSublayer(video)
        if stage.dark {
            let veil = CALayer()
            let colour = SettingsStagePainter.darkVeil(soft: false)
            veil.backgroundColor = colour.color
            veil.opacity = Float(colour.opacity)
            veil.frame = video.frame
            content.addSublayer(veil)
        }
        var filters: [CIFilter] = []
        if stage.blur > 0, let blur = CIFilter(name: "CIGaussianBlur") { // Not localized: a filter name
            blur.setDefaults()
            blur.setValue(stage.blur, forKey: kCIInputRadiusKey)
            filters.append(blur)
        }
        if stage.saturation != 1, let filter = CIFilter(name: "CIColorControls") { // Not localized: a filter name
            filter.setDefaults()
            filter.setValue(stage.saturation, forKey: kCIInputSaturationKey)
            filters.append(filter)
        }
        content.filters = filters.isEmpty ? nil : filters
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        windowObservers = []
        guard let newWindow else { return }
        windowObservers = [NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification,
                           NSWindow.didResignKeyNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: newWindow, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updatePlayback() }
            }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updatePlayback()
    }

    override func viewDidHide() {
        super.viewDidHide()
        updatePlayback()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        updatePlayback()
    }

    /// The video plays while some stage showing it is on screen in the
    /// window the user is working in. Each frame has the window server
    /// composite the whole window again, which costs as much drawn by code
    /// as decoded; behind another App's window the stage holds its frame.
    private func updatePlayback() {
        let showing = !Self.isStill && stage != nil && !isHiddenOrHasHiddenAncestor
            && window.map { $0.isVisible && $0.isKeyWindow && $0.occlusionState.contains(.visible) } == true
        StageVideo.shared.setShowing(showing, by: self)
    }
}

/// The Editor Mode Menu over its flowing stage. On macOS 26 and later the
/// system's Liquid Glass, cut to the Menu's glass shape, sees the stage
/// behind it as the Runtime Mode glass sees the desktop; before that the
/// stage, blurred as the keys' glass sees it (`blur(24px) saturate(1.7)`),
/// lies in a view cut to that shape each time the Menu draws, under the
/// Menu.
final class MenuEditorStageView: NSView {
    struct Backdrop: Equatable {
        /// The whole stage, and where its top-left corner is in the Menu's
        /// canvas, measured down from the top.
        var size: CGSize
        var origin: CGPoint
        var dark: Bool
    }

    let menuView: RadialMenuView
    var backdrop: Backdrop? {
        didSet { if backdrop != oldValue { updateBackdrop() } }
    }
    private let clip = PassThroughView()
    private let host = FlowingStageLayerView()
    private let mask = CAShapeLayer()
    /// The Liquid Glass, on macOS 26 and later.
    private var liquid: NSView?

    init(menuView menu: RadialMenuView) {
        self.menuView = menu
        super.init(frame: menu.frame)
        // A frozen stage is a snapshot rendered off screen, where the
        // system's glass draws nothing: it keeps the painted glass.
        if #available(macOS 26.0, *), !FlowingStage.isFrozen {
            let pane = MenuLiquidGlassView(frame: bounds)
            liquid = pane
            addSubview(pane)
        } else {
            clip.wantsLayer = true
            clip.layer?.mask = mask
            clip.addSubview(host)
            addSubview(clip)
        }
        addSubview(menu)
        menuView.usesLiquidGlass = liquid != nil
        menuView.onDisplay = { [weak self] in self?.updateMask() }
        menuView.onGlassShapeChange = { [weak self] in self?.updateMask() }
        updateBackdrop()
    }

    required init?(coder: NSCoder) { fatalError("MenuEditorStageView is not decoded from a nib") }

    override func layout() {
        super.layout()
        for view in [clip, menuView, liquid].compactMap({ $0 }) where view.frame != bounds { view.frame = bounds }
        placeHost()
        updateMask()
    }

    private func updateBackdrop() {
        clip.isHidden = backdrop == nil || HostStyle.reduceTransparency
        liquid?.isHidden = backdrop == nil || HostStyle.reduceTransparency
        menuView.drawsOverGlass = backdrop != nil
        updateMask()
        guard liquid == nil else { return }
        guard let backdrop else { host.stage = nil; return }
        host.stage = .init(size: backdrop.size, dark: backdrop.dark, blur: 24, saturation: 1.7)
        placeHost()
    }

    /// The host is the whole stage, placed so the stage lines up with the
    /// one around the Menu; the clip view cuts it to the canvas.
    private func placeHost() {
        guard let backdrop else { return }
        let frame = NSRect(x: backdrop.origin.x, y: bounds.height - backdrop.origin.y - backdrop.size.height,
                           width: backdrop.size.width, height: backdrop.size.height)
        if host.frame != frame { host.frame = frame }
    }

    private func updateMask() {
        if #available(macOS 26.0, *), let pane = liquid as? MenuLiquidGlassView {
            if !pane.isHidden { pane.show(menuView.glassShape, appearance: menuView.appearance) }
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = clip.bounds
        mask.path = menuView.glassShape
        CATransaction.commit()
    }
}

/// A view that never takes the pointer, for what lies under the Menu.
private final class PassThroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
