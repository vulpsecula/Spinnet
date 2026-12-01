import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Paints the Settings stage as its boards draw it in CSS, at any size:
/// `linear-gradient(165deg, #d9e5fd, #b9ccf2 52%, #e8d8c3)` under three
/// elliptical glows, then two soft blobs (blue at the left, sand at the
/// bottom right). The stage and the glass over it are painted from the
/// same pixels, so the blur behind a panel is exactly the stage it covers.
enum SettingsStagePainter {
    /// The boards' stage size; larger stages scale every shape.
    static let design = CGSize(width: 1036, height: 736)

    private struct Key: Hashable { let width: Int, height: Int, scale: Int, dark: Bool, soft: Bool, blur: Int }
    @MainActor private static var cache: [Key: CGImage] = [:]
    /// Browsers blur and saturate in sRGB, not in linear light; working in
    /// sRGB keeps the blurred blobs as saturated as the boards'.
    private static let context = CIContext(options: [.useSoftwareRenderer: false,
                                                     .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])

    /// The stage at `size` points, or blurred by `blur` and saturated by
    /// `saturation` for the glass that sits over it.
    @MainActor
    /// `soft` is the content pages' stage: the same light, its blobs fainter
    /// (38% and 55% instead of 72% and 86%).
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

    private static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    private static func bitmap(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// One of the stage's two soft blobs: an ellipse with a left-to-right
    /// gradient, rotated, blurred and faded.
    struct Blob {
        let from: UInt32, to: UInt32
        /// In the design's points.
        let frame: CGRect
        let rotation: CGFloat
        let blur: CGFloat
        let opacity: CGFloat
    }

    static func blobs(dark: Bool, soft: Bool) -> [Blob] {
        [Blob(from: 0x5B82DC, to: 0x9FB8EE, frame: CGRect(x: -240, y: 300, width: 920, height: 300), rotation: -14, blur: 28,
              opacity: dark ? (soft ? 0.16 : 0.28) : (soft ? 0.38 : 0.72)),
         Blob(from: 0xF7DCBD, to: 0xEED0AD, frame: CGRect(x: 440, y: 520, width: 720, height: 260), rotation: -10, blur: 30,
              opacity: dark ? (soft ? 0.09 : 0.14) : (soft ? 0.55 : 0.86))]
    }

    private static func paint(size: CGSize, scale: CGFloat, dark: Bool, soft: Bool) -> CGImage? {
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        guard let ctx = bitmap(width: width, height: height) else { return nil }
        paintBase(ctx, size: size, scale: scale, height: height, dark: dark)
        for blob in blobs(dark: dark, soft: soft) {
            guard let blurred = blobImage(blob, size: size, scale: scale, margin: 0, blur: blob.blur) else { continue }
            ctx.saveGState()
            ctx.setAlpha(blob.opacity)
            // Back to device pixels with y up for drawing a whole image.
            ctx.scaleBy(x: 1 / scale, y: -1 / scale)
            ctx.translateBy(x: 0, y: -CGFloat(height))
            ctx.draw(blurred, in: CGRect(x: 0, y: 0, width: width, height: height))
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    /// The gradient and the three glows, in a context set up for pixels.
    private static func paintBase(_ ctx: CGContext, size: CGSize, scale: CGFloat, height: Int, dark: Bool) {
        // Work in points with the origin at the top left, as CSS does.
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scale, y: -scale)
        let sx = size.width / design.width, sy = size.height / design.height
        let space = CGColorSpace(name: CGColorSpace.sRGB)!

        // linear-gradient(165deg, …): the line runs through the centre,
        // just right of straight down.
        let base = dark ? [rgb(0x1C2233), rgb(0x141826), rgb(0x241F22)] : [rgb(0xD9E5FD), rgb(0xB9CCF2), rgb(0xE8D8C3)]
        let linear = CGGradient(colorsSpace: space, colors: base as CFArray, locations: [0, 0.52, 1])!
        ctx.drawLinearGradient(linear, start: CGPoint(x: 0.378 * size.width, y: -0.142 * size.height),
                               end: CGPoint(x: 0.622 * size.width, y: 1.142 * size.height),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

        // radial-gradient(<rx> <ry> at <x> <y>, colour, transparent <end>)
        func glow(_ hex: UInt32, x: CGFloat, y: CGFloat, rx: CGFloat, ry: CGFloat, end: CGFloat) {
            let gradient = CGGradient(colorsSpace: space, colors: [rgb(hex), rgb(hex, 0)] as CFArray, locations: [0, end])!
            ctx.saveGState()
            ctx.translateBy(x: x * size.width, y: y * size.height)
            ctx.scaleBy(x: 1, y: (ry * sy) / (rx * sx))
            ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: rx * sx,
                                   options: [])
            ctx.restoreGState()
        }
        glow(dark ? 0x26304A : 0xDFE9FF, x: 0.06, y: 0.06, rx: 640, ry: 460, end: 0.70)
        glow(dark ? 0x24305A : 0xAAC0F2, x: 0.98, y: 0.02, rx: 560, ry: 460, end: 0.66)
        glow(dark ? 0x3A2E26 : 0xF2DFC6, x: 0.86, y: 1.0, rx: 720, ry: 520, end: 0.64)
    }

    /// A blob alone on a clear canvas `margin` points larger than the stage
    /// on every side, blurred by `blur`.
    private static func blobImage(_ blob: Blob, size: CGSize, scale: CGFloat, margin: CGFloat, blur: CGFloat) -> CGImage? {
        let full = CGSize(width: size.width + margin * 2, height: size.height + margin * 2)
        let width = Int((full.width * scale).rounded()), height = Int((full.height * scale).rounded())
        guard let layer = bitmap(width: width, height: height) else { return nil }
        let sx = size.width / design.width, sy = size.height / design.height
        layer.translateBy(x: 0, y: CGFloat(height))
        layer.scaleBy(x: scale, y: -scale)
        let rect = CGRect(x: blob.frame.minX * sx + margin, y: blob.frame.minY * sy + margin,
                          width: blob.frame.width * sx, height: blob.frame.height * sy)
        layer.translateBy(x: rect.midX, y: rect.midY)
        layer.rotate(by: blob.rotation * .pi / 180)
        let local = CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height)
        layer.addEllipse(in: local)
        layer.clip()
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let gradient = CGGradient(colorsSpace: space, colors: [rgb(blob.from), rgb(blob.to)] as CFArray, locations: [0, 1])!
        layer.drawLinearGradient(gradient, start: CGPoint(x: local.minX, y: 0), end: CGPoint(x: local.maxX, y: 0), options: [])
        guard let shape = layer.makeImage() else { return nil }
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = CIImage(cgImage: shape)
        filter.radius = Float(blur * scale)
        guard let output = filter.outputImage else { return nil }
        return context.createCGImage(output, from: CGRect(x: 0, y: 0, width: width, height: height))
    }

    // MARK: Flowing stage

    /// The Menu and Appearance stage in parts, for drifting the blobs: the
    /// gradient and glows, then each blob on its own canvas `margin` points
    /// larger than the stage, so a drifting blob never shows an edge. With
    /// `blur`, every part is blurred for the glass over it; the glass's
    /// saturation is applied once they are put together, as saturating each
    /// part alone would clip its strong blue.
    struct Layers {
        let base: CGImage
        let blobs: [(image: CGImage, blob: Blob)]
        let margin: CGFloat
    }

    private struct LayersKey: Hashable { let width: Int, height: Int, scale: Int, dark: Bool, blur: Int }
    @MainActor private static var layersCache: [LayersKey: Layers] = [:]

    @MainActor
    static func layers(size: CGSize, scale: CGFloat, dark: Bool, blur: CGFloat = 0) -> Layers? {
        guard size.width >= 1, size.height >= 1 else { return nil }
        let key = LayersKey(width: Int(size.width.rounded()), height: Int(size.height.rounded()), scale: Int(scale * 10),
                            dark: dark, blur: Int(blur * 10))
        if let cached = layersCache[key] { return cached }
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        guard let ctx = bitmap(width: width, height: height) else { return nil }
        paintBase(ctx, size: size, scale: scale, height: height, dark: dark)
        guard var base = ctx.makeImage() else { return nil }
        if blur > 0 {
            let filter = CIFilter.gaussianBlur()
            filter.inputImage = CIImage(cgImage: base).clampedToExtent()
            filter.radius = Float(blur * scale)
            if let output = filter.outputImage,
               let blurred = context.createCGImage(output, from: CGRect(x: 0, y: 0, width: width, height: height)) {
                base = blurred
            }
        }
        let margin = (size.width / design.width) * 320
        // Two Gaussian blurs in a row are one whose radius is the root of
        // the sum of their squares.
        let parts = blobs(dark: dark, soft: false).compactMap { blob in
            blobImage(blob, size: size, scale: scale, margin: margin,
                      blur: (blob.blur * blob.blur + blur * blur).squareRoot()).map { (image: $0, blob: blob) }
        }
        let layers = Layers(base: base, blobs: parts, margin: margin)
        if layersCache.count > 12 { layersCache.removeAll() }
        layersCache[key] = layers
        return layers
    }

    /// How each blob drifts: slow sines with unrelated periods, so the
    /// light never visibly repeats, each zero at time zero, where the stage
    /// is the boards'. Amplitudes are in design points and degrees.
    struct Wave {
        let amplitude: CGFloat
        let period: Double
        var phase: Double = 0

        func value(at time: TimeInterval) -> CGFloat {
            amplitude * CGFloat(sin(2 * .pi * time / period + phase) - sin(phase))
        }
    }

    struct Drift { let dx: [Wave], dy: [Wave], rotation: [Wave], scale: [Wave] }

    static let drifts: [Drift] = [
        Drift(dx: [Wave(amplitude: 140, period: 14), Wave(amplitude: 36, period: 6.3, phase: 1.1)],
              dy: [Wave(amplitude: 70, period: 11, phase: 0.6)],
              rotation: [Wave(amplitude: 11, period: 17, phase: 2.1)],
              scale: [Wave(amplitude: 0.14, period: 13, phase: 0.3)]),
        Drift(dx: [Wave(amplitude: -120, period: 16, phase: 0.9), Wave(amplitude: 30, period: 7.1)],
              dy: [Wave(amplitude: -60, period: 12, phase: 1.7)],
              rotation: [Wave(amplitude: -10, period: 19)],
              scale: [Wave(amplitude: 0.12, period: 15, phase: 2.4)])
    ]
}

/// The Menu and Appearance stage with its blobs drifting, or the glass over
/// it: the same parts on the same clock, blurred for glass, so the light
/// seen through a panel is always the light behind it. Core Animation runs
/// the drift, so the window draws nothing per frame. Still under Reduce
/// Motion and while frozen for snapshots, and then exactly the boards'.
struct FlowingStage: View {
    @Environment(\.displayScale) private var displayScale
    let size: CGSize
    let dark: Bool
    var blur: CGFloat = 0
    var saturation: Double = 1

    /// Holds every flowing stage at time zero, as the boards draw it.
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

/// The flowing stage in layers: the gradient and glows, and each blob on
/// its own layer with additive Core Animation waves for its drift, all
/// saturated together for glass. Every instance reads the same clock, so
/// the stage and each glass over it move as one.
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

    override func draw(_ dirtyRect: NSRect) {
        guard let stillImage, let stage, let context = NSGraphicsContext.current?.cgContext else { return }
        context.interpolationQuality = .high
        context.draw(stillImage, in: CGRect(origin: .zero, size: stage.size))
    }
    /// Pixels per point of the drifting parts: they are soft through and
    /// through, so half a pixel per point loses nothing and keeps a dozen
    /// stage-sized layers small.
    static let layerScale: CGFloat = 0.5

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerUsesCoreImageFilters = true
        layer?.addSublayer(content)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("FlowingStageLayerView is not decoded from a nib") }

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
        defer { CATransaction.commit() }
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
        let scale = Self.layerScale
        guard let layers = SettingsStagePainter.layers(size: size, scale: scale, dark: stage.dark, blur: stage.blur) else { return }
        let base = CALayer()
        base.contents = layers.base
        base.frame = CGRect(origin: .zero, size: size)
        content.addSublayer(base)
        // This view's layer runs y up; the design's points run y down.
        let unit = size.width / SettingsStagePainter.design.width
        let unitY = size.height / SettingsStagePainter.design.height
        let now = CACurrentMediaTime()
        for (index, part) in layers.blobs.enumerated() {
            let full = CGSize(width: size.width + layers.margin * 2, height: size.height + layers.margin * 2)
            let centre = CGPoint(x: part.blob.frame.midX * unit, y: size.height - part.blob.frame.midY * unitY)
            let blob = CALayer()
            blob.contents = part.image
            blob.opacity = Float(part.blob.opacity)
            blob.bounds = CGRect(origin: .zero, size: full)
            blob.anchorPoint = CGPoint(x: (centre.x + layers.margin) / full.width, y: (centre.y + layers.margin) / full.height)
            blob.position = centre
            let drift = SettingsStagePainter.drifts[index % SettingsStagePainter.drifts.count]
            let tracks: [(String, [SettingsStagePainter.Wave], CGFloat)] = [
                ("transform.translation.x", drift.dx, unit), ("transform.translation.y", drift.dy, -unit),
                ("transform.rotation.z", drift.rotation, -.pi / 180), ("transform.scale", drift.scale, 1)
            ]
            for (keyPath, waves, factor) in tracks {
                for (number, wave) in waves.enumerated() {
                    let animation = CAKeyframeAnimation(keyPath: keyPath)
                    let steps = 48
                    animation.values = (0...steps).map { step in
                        wave.value(at: wave.period * Double(step) / Double(steps)) * factor
                    }
                    animation.keyTimes = (0...steps).map { NSNumber(value: Double($0) / Double(steps)) }
                    animation.calculationMode = .cubic
                    animation.duration = wave.period
                    animation.repeatCount = .infinity
                    animation.isAdditive = true
                    // Every stage picks up the waves where the shared clock
                    // has them, so separate layers stay in step.
                    animation.timeOffset = now.truncatingRemainder(dividingBy: wave.period)
                    animation.isRemovedOnCompletion = false
                    blob.add(animation, forKey: "\(keyPath)-\(number)")
                }
            }
            content.addSublayer(blob)
        }
        if stage.saturation != 1, let filter = CIFilter(name: "CIColorControls") { // Not localized: a filter name
            filter.setDefaults()
            filter.setValue(stage.saturation, forKey: kCIInputSaturationKey)
            content.filters = [filter]
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Animations stop when a layer leaves its window; start them again.
        if window != nil { rebuild() }
    }
}

/// The Editor Mode Menu over its flowing stage: the stage, blurred as the
/// keys' glass sees it (`blur(24px) saturate(1.7)`), in a view cut to the
/// Menu's glass shape each time the Menu draws, under the Menu.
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

    init(menuView menu: RadialMenuView) {
        self.menuView = menu
        super.init(frame: menu.frame)
        clip.wantsLayer = true
        clip.layer?.mask = mask
        clip.addSubview(host)
        addSubview(clip)
        addSubview(menu)
        menuView.onDisplay = { [weak self] in self?.updateMask() }
        updateBackdrop()
    }

    required init?(coder: NSCoder) { fatalError("MenuEditorStageView is not decoded from a nib") }

    override func layout() {
        super.layout()
        for view in [clip, menuView] as [NSView] where view.frame != bounds { view.frame = bounds }
        placeHost()
        updateMask()
    }

    private func updateBackdrop() {
        clip.isHidden = backdrop == nil || HostStyle.reduceTransparency
        menuView.drawsOverGlass = backdrop != nil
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = clip.bounds
        mask.path = Self.cgPath(menuView.glassShape)
        CATransaction.commit()
    }

    static func cgPath(_ shape: NSBezierPath) -> CGPath {
        let path = CGMutablePath()
        var points = [NSPoint](repeating: .zero, count: 3)
        for index in 0..<shape.elementCount {
            switch shape.element(at: index, associatedPoints: &points) {
            case .moveTo: path.move(to: points[0])
            case .lineTo: path.addLine(to: points[0])
            case .curveTo, .cubicCurveTo: path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .quadraticCurveTo: path.addQuadCurve(to: points[1], control: points[0])
            case .closePath: path.closeSubpath()
            @unknown default: break
            }
        }
        return path
    }
}

/// A view that never takes the pointer, for what lies under the Menu.
private final class PassThroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
