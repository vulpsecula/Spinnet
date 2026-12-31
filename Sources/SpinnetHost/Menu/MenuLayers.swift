import AppKit
import SpinnetCore

/// Drawing the whole Menu takes 25 to 35 ms, several frames, so each part is
/// drawn once and Core Animation moves it; a frame of a motion here must draw
/// nothing. A moving key is shown as shapes made from the path its drawing
/// uses; one at rest is a picture, which costs the window server a quarter of
/// that.
final class MenuLayers {
    enum Part: Hashable {
        case glassShadow
        case glassShadowReach(Int)
        case key(Int)
        case keyShadow(Int)
        case gap(Int)
        case text(Int, raise: CGFloat)
        case icon(Int, raise: CGFloat)
        case badge(Int, raise: CGFloat)
        case hub
        case hint(Int)
        case alternate(item: Int, action: Int, isRaised: Bool)
        case alternateGlassShadow(item: Int, raised: Int?)
    }

    struct Subject: Equatable {
        var slot: MenuSlotPresentation?
        var isEmpty = false
        var outline: NSColor?
        var offersDrop = false
        var cap: ObjectIdentifier?
        var caption: String?
    }

    private struct Picture {
        let image: CGImage?
        let rect: CGRect
        let subject: Subject
        let layout: RadialMenuLayout
    }

    private unowned let view: RadialMenuView
    let glassCut = CALayer()
    private let cutDisc = CAShapeLayer(), cutKeys = CAShapeLayer(), cutAlternates = CAShapeLayer()

    let root = CALayer()
    private let glassShadows = CALayer(), glassShadow = CALayer(), alternateGlassShadow = CALayer()
    private let outsideKeys = CAShapeLayer()
    private let keys = CALayer(), gap = CALayer(), incomingRing = CAShapeLayer()
    private let labels = CALayer(), hub = CALayer(), hint = CALayer(), alternates = CALayer()
    private var slotLayers: [SlotLayers] = []

    private var pictures: [Part: Picture] = [:]
    private var otherCount: [Part: Picture] = [:]
    private var drawnFor: (look: RadialMenuView.Look, bounds: CGRect, scale: CGFloat, space: CGColorSpace?)?
    private var colours = KeyColours(palette: .make(dark: false, overGlass: false), space: nil)

    private enum Turn: Int {
        case stretched
        case stretchedShadow
        case key
        case hover
    }
    private var ahead: [(part: Part, turn: Turn)] = []
    private var drawsAhead: Timer?
    private var shown: (layout: RadialMenuLayout, resized: TimeInterval)?

    private(set) var drawnPictures = 0

    init(view: RadialMenuView) {
        self.view = view
        for shape in [cutDisc, cutKeys, cutAlternates] { glassCut.addSublayer(shape) }
        root.masksToBounds = true
        root.zPosition = -1
        outsideKeys.fillRule = .evenOdd
        glassShadows.addSublayer(glassShadow)
        glassShadows.addSublayer(alternateGlassShadow)
        keys.addSublayer(gap)
        for layer in [glassShadows, keys, incomingRing, labels, hub, hint, alternates] { root.addSublayer(layer) }
    }

    deinit { drawsAhead?.invalidate() }

    func update() {
        guard let layer = view.layer, !view.bounds.isEmpty else { return }
        if root.superlayer !== layer { layer.addSublayer(root) }
        dropStalePictures()
        if colours.palette != view.palette || colours.space != drawnFor?.space {
            colours = KeyColours(palette: view.palette, space: drawnFor?.space)
        }
        view.beginSlotMotion()
        let now = CACurrentMediaTime()
        keepPicturesOfOtherCount()
        if shown?.layout != view.layout {
            shown = (view.layout, shown.flatMap { scale(from: $0.layout) } == nil ? 0 : now)
        }
        motion = MenuMotion(moments: view.motionMoments(from: now))
        withoutLayerActions {
            for layer in [root, glassShadows, keys, incomingRing, labels, alternates] where layer.frame != view.bounds {
                layer.frame = view.bounds
            }
            let slots = view.slots.indices
            while slotLayers.count > slots.count { slotLayers.removeLast().remove() }
            while slotLayers.count < slots.count { slotLayers.append(SlotLayers(shadows: glassShadows, keys: keys, labels: labels)) }
            var paths: [Int: MenuTrack<CGPath>] = [:]
            for index in slots where index != view.slotDragPlaceholderIndex {
                paths[index] = track(view.isSlotMoving(at: index, after: now)) { self.view.keyPath(at: index) }
            }
            showGlass(paths)
            for index in slots { showSlot(index, path: paths[index]) }
            showGap()
            showIncomingRing(paths)
            _ = show(.hub, in: hub)
            showHint()
            showAlternateRing()
        }
        prepareAhead()
    }

    func cutGlass() {
        motion = MenuMotion(moments: [CACurrentMediaTime()])
        withoutLayerActions {
            var paths: [Int: MenuTrack<CGPath>] = [:]
            for index in view.slots.indices where index != view.slotDragPlaceholderIndex {
                paths[index] = MenuTrack(end: view.keyPath(at: index), values: [])
            }
            showGlassCut(paths)
        }
    }

    func carry(_ layer: CALayer, withSlotAt index: Int) {
        let now = CACurrentMediaTime(), key = "carried" // Not localized: an animation's key
        layer.removeAnimation(forKey: key)
        guard view.isSlotMoving(at: index, after: now) else { return }
        let motion = MenuMotion(moments: view.motionMoments(from: now))
        let end = view.at(.infinity) { view.labelCentre(at: index) }
        guard let animation = motion.animation("position", values: motion.moments.map { moment in
            let place = view.at(moment) { view.labelCentre(at: index) }
            return NSValue(point: CGPoint(x: place.x - end.x, y: place.y - end.y))
        }, on: layer) else { return }
        animation.isAdditive = true
        layer.add(animation, forKey: key)
    }

    private var motion = MenuMotion(moments: [0])

    private func track<Value>(_ moves: Bool, _ value: () -> Value) -> MenuTrack<Value> {
        MenuTrack(end: view.at(.infinity, value), values: moves ? motion.moments.map { view.at($0, value) } : [])
    }

    private func showGlass(_ paths: [Int: MenuTrack<CGPath>]) {
        showGlassCut(paths)
        glassShadows.isHidden = !view.hubIsGlass
        guard view.hubIsGlass else { return }
        _ = show(.glassShadow, in: glassShadow)
        let risen = raisedKeys(paths), alternateKeys = view.at(.infinity) { view.alternateKeyPaths }
        if risen == nil, alternateKeys.isEmpty {
            if glassShadows.mask != nil { glassShadows.mask = nil }
        } else {
            if glassShadows.mask !== outsideKeys { glassShadows.mask = outsideKeys }
            let everything = view.bounds.insetBy(dx: -200, dy: -200)
            motion.set("path", of: outsideKeys, to: (risen ?? MenuTrack(end: CGMutablePath(), values: [])).map { keys -> CGPath in
                let path = CGMutablePath()
                path.addRect(everything)
                path.addPath(keys)
                alternateKeys.forEach { path.addPath($0) }
                return path
            })
        }
        if let item = view.alternateRingItemIndex, !alternateKeys.isEmpty {
            let raised = alternateKeys.indices.first { view.isAlternateRaised($0, of: item) }
            _ = show(.alternateGlassShadow(item: item, raised: raised), in: alternateGlassShadow)
        } else {
            alternateGlassShadow.isHidden = true
        }
    }

    private func showGlassCut(_ paths: [Int: MenuTrack<CGPath>]) {
        if glassCut.frame != view.bounds { glassCut.frame = view.bounds }
        cutDisc.path = view.discPath
        motion.set("path", of: cutKeys, to: raisedKeys(paths) ?? MenuTrack(end: CGMutablePath(), values: []))
        let alternateKeys = CGMutablePath()
        view.at(.infinity) { view.alternateKeyPaths }.forEach { alternateKeys.addPath($0) }
        cutAlternates.path = alternateKeys
    }

    private func raisedKeys(_ paths: [Int: MenuTrack<CGPath>]) -> MenuTrack<CGPath>? {
        let raised = paths.filter { index, path in path.moves || view.raiseTarget(at: index) > 0 }.sorted { $0.key < $1.key }.map(\.value)
        guard !raised.isEmpty else { return nil }
        func joined(_ paths: [CGPath]) -> CGPath {
            let path = CGMutablePath()
            paths.forEach { path.addPath($0) }
            return path
        }
        return MenuTrack(end: joined(raised.map(\.end)), values: raised.contains(where: \.moves) ? motion.moments.indices.map { moment in
            joined(raised.map { $0.moves ? $0.values[moment] : $0.end })
        } : [])
    }

    private func showSlot(_ index: Int, path: MenuTrack<CGPath>?) {
        let layers = slotLayers[index]
        guard let path else { return layers.hide() }
        let moves = path.moves, target = view.raiseTarget(at: index)
        let raise = track(moves) { self.view.raiseValue(at: index) }
        let centre = CGPoint(x: view.bounds.midX, y: view.bounds.midY)

        let rests = !moves && target == 0 && view.hoveredIndex != index
        if rests, let picture = picture(.key(index), isNeeded: false) {
            place(picture, in: layers.picture)
            layers.key.isHidden = true
        } else {
            layers.picture.isHidden = true
            layers.key.isHidden = false
            view.effectiveAppearance.performAsCurrentDrawingAppearance {
                layers.key.show(path, raise: raise, colours: colours, across: view.discRect,
                                tint: track(moves) { self.view.showsHoverTint(at: index) ? 1 : 0 },
                                outline: view.emptySlotOutline(at: index).map { colour in
                                    (colour, track(moves) { self.view.keyPath(at: index, inset: self.view.emptySlotInset) })
                                }, in: motion)
            }
        }
        motion.set("zPosition", of: layers.key, to: raise)

        let casts = raise.end > 0 || raise.values.contains { $0 > 0 }
        for (part, layer) in [(Part.keyShadow(index), layers.key.shadow), (.glassShadowReach(index), layers.glassShadowReach)] {
            guard casts, layer !== layers.glassShadowReach || view.hubIsGlass, show(part, in: layer, around: centre) else {
                layer.isHidden = true
                continue
            }
            motion.set("opacity", of: layer, to: raise.map { min(max($0, 0), 1) })
            motion.set("transform", of: layer, to: track(moves) { NSValue(caTransform3D: self.view.ringTransform(at: index)) })
        }

        let opacity = track(moves) { self.view.labelOpacity(at: index) }
        let label = track(moves) { self.view.labelCentre(at: index) }
        let growth = track(moves) { self.view.iconGrowth(at: index) }
        for (part, layer) in [(Part.text(index, raise: target), layers.text), (.icon(index, raise: target), layers.icon),
                              (.badge(index, raise: target), layers.badge)] {
            guard show(part, in: layer) else { continue }
            let place = layer.position
            motion.set("opacity", of: layer, to: opacity)
            motion.set("position", of: layer, to: label.map {
                NSValue(point: CGPoint(x: place.x + $0.x - label.end.x, y: place.y + $0.y - label.end.y))
            })
            if layer === layers.icon { motion.set("transform.scale", of: layer, to: growth.map { $0 / growth.end }) }
        }
    }

    private func showGap() {
        if let index = view.slotDragPlaceholderIndex { _ = show(.gap(index), in: gap) } else { gap.isHidden = true }
    }

    private func showIncomingRing(_ paths: [Int: MenuTrack<CGPath>]) {
        guard let index = view.presetIncomingIndex, let path = paths[index] else { return incomingRing.isHidden = true }
        incomingRing.isHidden = false
        incomingRing.fillRule = .evenOdd
        incomingRing.lineWidth = RadialMenuView.incomingRingWidth
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            incomingRing.fillColor = view.incomingRingFill.cgColor
            incomingRing.strokeColor = view.editorAccentColor.cgColor
        }
        motion.set("path", of: incomingRing, to: path)
    }

    private func showHint() {
        guard let index = view.hintSlot else { return hint.isHidden = true }
        let lift = track(!motion.moments.isEmpty) { self.view.hintLift(at: index) }
        guard lift.end > 0 || lift.moves, show(.hint(index), in: hint) else { return hint.isHidden = true }
        motion.set("opacity", of: hint, to: lift)
    }

    private func showAlternateRing() {
        guard let item = view.alternateRingItemIndex, let actions = view.slots[item].item?.alternateActions else {
            alternates.sublayers = nil
            return
        }
        while alternates.sublayers?.count ?? 0 < actions.count { alternates.addSublayer(CALayer()) }
        for (action, layer) in (alternates.sublayers ?? []).enumerated() {
            guard actions.indices.contains(action) else { layer.isHidden = true; continue }
            let isRaised = view.isAlternateRaised(action, of: item)
            layer.zPosition = isRaised ? 1 : 0
            _ = show(.alternate(item: item, action: action, isRaised: isRaised), in: layer)
        }
    }

    private func show(_ part: Part, in layer: CALayer, around: CGPoint? = nil) -> Bool {
        guard let picture = picture(part), picture.image != nil else {
            layer.isHidden = true
            return false
        }
        place(picture, in: layer, around: around)
        return true
    }

    private func place(_ picture: Picture, in layer: CALayer, around point: CGPoint? = nil) {
        layer.isHidden = false
        layer.contents = picture.image
        var rect = picture.rect
        if let scale = scale(of: picture), scale != 1 {
            let centre = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            rect = CGRect(x: centre.x + (rect.minX - centre.x) * scale, y: centre.y + (rect.minY - centre.y) * scale,
                          width: rect.width * scale, height: rect.height * scale)
        }
        layer.bounds = CGRect(origin: .zero, size: rect.size)
        layer.anchorPoint = point.map { CGPoint(x: ($0.x - rect.minX) / rect.width, y: ($0.y - rect.minY) / rect.height) }
            ?? CGPoint(x: 0.5, y: 0.5)
        layer.position = point ?? CGPoint(x: rect.midX, y: rect.midY)
    }

    /// Set where the pictures must not depend on the display, as in tests.
    var pixelsPerPoint: CGFloat?

    private func dropStalePictures() {
        let look = view.look, bounds = view.bounds
        let scale = pixelsPerPoint ?? view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let space = view.window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)
        if let drawn = drawnFor, drawn.look == look, drawn.scale == scale, drawn.space == space {
            guard drawn.bounds != bounds else { return }
            recenterPictures(from: drawn.bounds, to: bounds, scale: scale)
        } else {
            pictures.removeAll(keepingCapacity: true)
        }
        drawnFor = (look, bounds, scale, space)
        otherCount = [:]
        ahead.removeAll()
    }

    private func recenterPictures(from old: CGRect, to new: CGRect, scale: CGFloat) {
        let dx = new.midX - old.midX, dy = new.midY - old.midY
        guard (dx * scale).rounded() == dx * scale, (dy * scale).rounded() == dy * scale else {
            pictures.removeAll(keepingCapacity: true)
            return
        }
        // A picture meeting the old canvas edge may be clipped. Hints also
        // choose their position from the available room around the Menu.
        let interior = old.insetBy(dx: 0.5 / scale, dy: 0.5 / scale)
        pictures = pictures.reduce(into: [:]) { kept, pair in
            let (part, picture) = pair
            if case .hint = part { return }
            guard self.scale(of: picture) != nil, interior.contains(picture.rect) else { return }
            let rect = picture.rect.offsetBy(dx: dx, dy: dy)
            guard new.contains(rect) else { return }
            kept[part] = Picture(image: picture.image, rect: rect, subject: picture.subject, layout: picture.layout)
        }
    }

    private func keepPicturesOfOtherCount() {
        guard view.mayChangeCountAgain else { return otherCount = [:] }
        guard let shown, shown.layout.itemCount != view.layout.itemCount else { return }
        let left = pictures
        pictures = otherCount.merging(left.filter { !$0.key.dependsOnCount }) { $1 }
        otherCount = left
    }

    private func scale(of picture: Picture) -> CGFloat? { scale(from: picture.layout) }

    private func scale(from drawn: RadialMenuLayout) -> CGFloat? {
        let now = view.layout
        guard drawn != now else { return 1 }
        let scale = now.outerRadius / drawn.outerRadius
        guard drawn.itemCount == now.itemCount, abs(drawn.innerRadius * scale - now.innerRadius) < 0.01,
              abs(drawn.itemCenterRadius * scale - now.itemCenterRadius) < 0.01 else { return nil }
        return scale
    }

    private func picture(_ part: Part, isNeeded: Bool = true) -> Picture? {
        if let picture = pictures[part] {
            if isRight(picture, for: part) { return picture }
            if isNeeded, drawsBetweenEvents, picture.subject == view.subject(of: part), scale(of: picture) != nil {
                drawBetweenEvents(part, part.isShadow ? .stretchedShadow : .stretched)
                return picture
            }
        }
        guard isNeeded || !drawsBetweenEvents else {
            drawBetweenEvents(part, .key)
            return nil
        }
        // Drawn in one pass, the canvases of a whole Menu would otherwise all
        // stay in memory until the pass ends.
        let picture = autoreleasepool { draw(part) }
        pictures[part] = picture
        return picture
    }

    private func draw(_ part: Part) -> Picture {
        let subject = view.subject(of: part)
        let raise: CGFloat
        switch part {
        case .glassShadowReach, .keyShadow, .alternateGlassShadow: raise = 1
        case .text(_, let its), .icon(_, let its), .badge(_, let its): raise = its
        default: raise = 0
        }
        return view.at(.infinity, raise: raise) {
            var image: CGImage?
            var rect = CGRect.null
            view.effectiveAppearance.performAsCurrentDrawingAppearance {
                rect = pixelAligned(view.room(for: part).intersection(view.bounds))
                guard !rect.isEmpty, let canvas = canvas(for: rect, { view.draw(part) }) else { return }
                switch part {
                case .glassShadowReach, .alternateGlassShadow:
                    guard let beneath = self.canvas(for: rect, { view.drawGlassShadow(beneath: part) }) else { return }
                    Self.takeAway(beneath.context, from: canvas.context)
                default: break
                }
                image = canvas.context.makeImage()
                drawnPictures += 1
            }
            return Picture(image: image, rect: rect, subject: subject, layout: view.layout)
        }
    }

    private func pixelAligned(_ rect: CGRect) -> CGRect {
        guard !rect.isNull, let scale = drawnFor?.scale else { return .null }
        let minX = (rect.minX * scale).rounded(.down) / scale, minY = (rect.minY * scale).rounded(.down) / scale
        return CGRect(x: minX, y: minY, width: (rect.maxX * scale).rounded(.up) / scale - minX,
                      height: (rect.maxY * scale).rounded(.up) / scale - minY)
    }

    private func canvas(for rect: CGRect, _ body: () -> Void) -> MenuCanvas? {
        guard let drawnFor, let space = drawnFor.space,
              let canvas = MenuCanvas(rect: rect, scale: drawnFor.scale, space: space) else { return nil }
        canvas.draw(flipped: view.isFlipped) {
            NSBezierPath(rect: view.bounds).addClip()
            body()
        }
        return canvas
    }

    private static func takeAway(_ beneath: CGContext, from whole: CGContext) {
        guard let target = whole.data, let under = beneath.data, whole.bytesPerRow == beneath.bytesPerRow else { return }
        let count = whole.bytesPerRow * whole.height
        let p = target.bindMemory(to: UInt8.self, capacity: count), q = under.bindMemory(to: UInt8.self, capacity: count)
        for pixel in stride(from: 0, to: count, by: 4) {
            let all = Int(p[pixel + 3]), part = Int(q[pixel + 3])
            guard part > 0 else { continue }
            guard all > part else {
                p[pixel] = 0; p[pixel + 1] = 0; p[pixel + 2] = 0; p[pixel + 3] = 0
                continue
            }
            let rest = ((all - part) * 255 + (255 - part) / 2) / (255 - part)
            for channel in 0..<3 { p[pixel + channel] = UInt8((Int(p[pixel + channel]) * rest + all / 2) / all) }
            p[pixel + 3] = UInt8(rest)
        }
    }

    var isReady: Bool { ahead.isEmpty && !pictures.isEmpty }

    private var drawsBetweenEvents: Bool { view.window?.isVisible == true }

    private func prepareAhead() {
        guard drawsBetweenEvents else { return }
        guard !view.dragRemovalArmed else {
            ahead.removeAll { $0.turn == .hover }
            return drawNextAhead()
        }
        var parts: [Part] = []
        for index in view.slots.indices where index != view.slotDragPlaceholderIndex {
            parts += [.icon(index, raise: 1), .text(index, raise: 1), .keyShadow(index), .key(index)]
            if view.hubIsGlass { parts.append(.glassShadowReach(index)) }
            if view.showsBadge(at: index) { parts.append(.badge(index, raise: 1)) }
        }
        if let item = view.alternateRingItemIndex {
            for action in (view.slots[item].item?.alternateActions ?? []).indices {
                parts.append(.alternate(item: item, action: action, isRaised: true))
                if view.hubIsGlass { parts.append(.alternateGlassShadow(item: item, raised: action)) }
            }
        }
        for part in parts where !isRight(pictures[part], for: part) { drawBetweenEvents(part, .hover) }
        drawNextAhead()
    }

    private func drawBetweenEvents(_ part: Part, _ turn: Turn) {
        if let index = ahead.firstIndex(where: { $0.part == part }) {
            guard turn.rawValue < ahead[index].turn.rawValue else { return }
            ahead.remove(at: index)
        }
        ahead.append((part, turn))
    }

    private func isRight(_ picture: Picture?, for part: Part) -> Bool {
        guard let picture else { return false }
        let drawn = picture.layout, now = view.layout
        guard drawn == now || !part.dependsOnCount && drawn.outerRadius == now.outerRadius
                && drawn.innerRadius == now.innerRadius else { return false }
        return picture.subject == view.subject(of: part)
    }

    private func drawNextAhead() {
        guard drawsAhead == nil, let next = ahead.map(\.turn.rawValue).min() else { return }
        let rest = (shown?.resized ?? 0) + Self.rest - CACurrentMediaTime()
        let timer = Timer(timeInterval: next > Turn.stretched.rawValue ? max(rest, 0.004) : 0.004, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.drawsAhead = nil
            self.drawAhead(for: 0.003)
            self.drawNextAhead()
        }
        drawsAhead = timer
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
    }

    private static let rest: TimeInterval = 0.12

    private func drawAhead(for time: TimeInterval) {
        let start = CACurrentMediaTime(), rests = start - (shown?.resized ?? 0) >= Self.rest
        while CACurrentMediaTime() - start < time,
              let index = ahead.indices.min(by: { (ahead[$0].turn.rawValue, $0) < (ahead[$1].turn.rawValue, $1) }) {
            let (part, turn) = ahead[index]
            guard turn == .stretched || rests else { break }
            ahead.remove(at: index)
            guard view.has(part), !isRight(pictures[part], for: part) else { continue }
            pictures[part] = draw(part)
            if turn == .stretched || turn == .stretchedShadow { view.needsDisplay = true }
        }
        if ahead.isEmpty { view.needsDisplay = true }
    }
}

private extension MenuLayers.Part {
    var dependsOnCount: Bool {
        switch self {
        case .glassShadow, .hub: return false
        default: return true
        }
    }

    var isShadow: Bool {
        switch self {
        case .glassShadow, .glassShadowReach, .keyShadow, .alternateGlassShadow: return true
        default: return false
        }
    }
}

private final class SlotLayers {
    let picture = CALayer(), key = KeyLayer()
    let text = CALayer(), icon = CALayer(), badge = CALayer()
    let glassShadowReach = CALayer()

    init(shadows: CALayer, keys: CALayer, labels: CALayer) {
        keys.addSublayer(picture)
        keys.addSublayer(key)
        for layer in [text, icon, badge] { labels.addSublayer(layer) }
        shadows.addSublayer(glassShadowReach)
    }

    private var all: [CALayer] { [picture, key, text, icon, badge, glassShadowReach] }
    func hide() { all.forEach { $0.isHidden = true } }
    func remove() { all.forEach { $0.removeFromSuperlayer() } }
}

private final class KeyLayer: CALayer {
    let shadow = CALayer()
    private let glass = CALayer(), shape = CAShapeLayer()
    private let fill = CAGradientLayer(), tint = CALayer()
    private let rim = CAGradientLayer(), rimShape = CAShapeLayer()
    private let hairline = CAShapeLayer(), border = CAShapeLayer(), outline = CAShapeLayer()

    override init() {
        super.init()
        shape.fillRule = .evenOdd
        glass.mask = shape
        rimShape.fillColor = nil
        rimShape.strokeColor = .black
        rimShape.lineWidth = 2
        rim.mask = rimShape
        rim.locations = [0, 0.55, 1]
        for layer in [fill, tint, rim] { glass.addSublayer(layer) }
        for edge in [hairline, border, outline] { edge.fillColor = nil }
        hairline.lineWidth = RadialMenuView.MenuPalette.hairlineWidth
        outline.lineDashPattern = RadialMenuView.emptySlotDash.map { NSNumber(value: Double($0)) }
        for layer in [shadow, glass, hairline, border, outline] { addSublayer(layer) }
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("KeyLayer is not decoded from a nib") }

    func show(_ path: MenuTrack<CGPath>, raise: MenuTrack<CGFloat>, colours: KeyColours, across disc: CGRect,
              tint tintOpacity: MenuTrack<CGFloat>, outline dashes: (NSColor, MenuTrack<CGPath>)?, in motion: MenuMotion) {
        let spans = path.map(\.boundingBoxOfPath)
        let room = spans.values.reduce(spans.end) { $0.union($1) }.insetBy(dx: -1, dy: -1)
        for layer in [glass, fill, tint, rim] {
            layer.bounds = room
            layer.position = CGPoint(x: room.midX, y: room.midY)
        }
        func height(_ y: CGFloat) -> NSValue { NSValue(point: CGPoint(x: 0.5, y: (y - room.minY) / room.height)) }

        motion.set("path", of: shape, to: path)
        motion.set("startPoint", of: fill, to: spans.map { height($0.maxY) })
        motion.set("endPoint", of: fill, to: spans.map { height($0.minY) })
        motion.set("colors", of: fill, to: raise.map(colours.fill))
        tint.isHidden = tintOpacity.end == 0 && !tintOpacity.values.contains { $0 > 0 }
        if !tint.isHidden {
            tint.backgroundColor = colours.hoverTint
            motion.set("opacity", of: tint, to: tintOpacity)
        }
        rim.isHidden = colours.rim == nil
        if let light = colours.rim {
            rim.colors = light
            rim.startPoint = height(disc.maxY).pointValue
            rim.endPoint = height(disc.minY).pointValue
            motion.set("path", of: rimShape, to: path)
        }
        for (edge, colour) in [(hairline, colours.hairline), (border, colours.border)] {
            edge.isHidden = colour == nil
            guard let colour else { continue }
            edge.strokeColor = colour
            motion.set("path", of: edge, to: path)
        }
        outline.isHidden = dashes == nil
        if let (colour, path) = dashes {
            outline.strokeColor = colour.cgColor(in: colours.space)
            motion.set("path", of: outline, to: path)
        }
    }
}

/// A palette's key colours as layers take them, in the display's own colour
/// space, which spares Core Animation the conversion. Working one out takes
/// some ten microseconds, and a rising key asks for a new pair with every
/// moment.
private final class KeyColours {
    let palette: RadialMenuView.MenuPalette
    let space: CGColorSpace?
    let hoverTint: CGColor
    let hairline: CGColor?, border: CGColor?
    let rim: [CGColor]?
    private var fills: [Int: [CGColor]] = [:]

    init(palette: RadialMenuView.MenuPalette, space: CGColorSpace?) {
        self.palette = palette
        self.space = space
        hoverTint = palette.hoverTint.cgColor(in: space)
        hairline = palette.keyHairline?.cgColor(in: space)
        border = palette.border?.cgColor(in: space)
        rim = palette.keyRim?.map { NSColor(srgbRed: 1, green: 1, blue: 1, alpha: $0).cgColor(in: space) }
    }

    private static let steps: CGFloat = 512

    func fill(raise: CGFloat) -> [CGColor] {
        let step = Int((raise * Self.steps).rounded())
        if let fill = fills[step] { return fill }
        let (top, bottom) = palette.keyFill(raise: CGFloat(step) / Self.steps)
        let fill = [top.cgColor(in: space), bottom.cgColor(in: space)]
        fills[step] = fill
        return fill
    }
}

private extension NSColor {
    func cgColor(in space: CGColorSpace?) -> CGColor {
        let colour = (usingColorSpace(.sRGB) ?? self).cgColor
        guard let space else { return colour }
        return colour.converted(to: space, intent: .defaultIntent, options: nil) ?? colour
    }
}

private struct MenuTrack<Value> {
    let end: Value
    let values: [Value]
    var moves: Bool { !values.isEmpty }

    func map<Other>(_ transform: (Value) -> Other) -> MenuTrack<Other> {
        MenuTrack<Other>(end: transform(end), values: values.map(transform))
    }
}

private struct MenuMotion {
    let start: TimeInterval
    let duration: TimeInterval
    let moments: [TimeInterval]
    private let keyTimes: [NSNumber]

    init(moments: [TimeInterval]) {
        let start = moments[0], duration = moments[moments.count - 1] - start
        self.start = start
        self.duration = duration
        self.moments = duration > 0 ? moments : []
        keyTimes = self.moments.map { NSNumber(value: ($0 - start) / duration) }
    }

    func set<Value>(_ property: String, of layer: CALayer, to track: MenuTrack<Value>) {
        layer.setValue(track.end, forKeyPath: property)
        if let animation = animation(property, values: track.values, on: layer) {
            layer.add(animation, forKey: property)
        } else {
            layer.removeAnimation(forKey: property)
        }
    }

    func animation(_ property: String, values: [Any], on layer: CALayer) -> CAKeyframeAnimation? {
        guard !values.isEmpty else { return nil }
        let animation = CAKeyframeAnimation(keyPath: property)
        animation.values = values
        animation.keyTimes = keyTimes
        animation.duration = duration
        animation.beginTime = layer.convertTime(start, from: nil)
        animation.fillMode = .backwards
        return animation
    }
}

/// An 8-bit bitmap the Menu's pictures are drawn into, over `rect` in the
/// view's coordinates. Drawn into a layer instead, the Menu's gradients and
/// shadows are recorded and rasterized by Core Animation in the window's
/// format: half floats on a display with extended range, ten times as slow.
///
/// It is AppKit's own, which measures shadows in points. A plain `CGContext`
/// measures them in pixels, and gave the Menu in Settings shadows half as
/// large as those of the Menu in use.
final class MenuCanvas {
    let context: CGContext
    /// Owns the memory `context` draws into.
    private let bitmap: NSBitmapImageRep

    init?(rect: CGRect, scale: CGFloat, space: CGColorSpace) {
        guard let colours = NSColorSpace(cgColorSpace: space), let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int((rect.width * scale).rounded()), pixelsHigh: Int((rect.height * scale).rounded()),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )?.retagging(with: colours) else { return nil }
        bitmap.size = rect.size
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext else { return nil }
        self.context = context
        self.bitmap = bitmap
        context.translateBy(x: -rect.minX, y: -rect.minY)
    }

    func draw(flipped: Bool = false, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: flipped)
        body()
        NSGraphicsContext.restoreGraphicsState()
    }
}
