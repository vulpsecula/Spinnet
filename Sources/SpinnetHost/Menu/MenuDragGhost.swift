import AppKit
import QuartzCore

/// What a drag in the Menu Editor carries under the pointer, as the
/// Settings drag design draws it: a glass chip with the dragged Menu Item's
/// icon and name, and under it a label naming what letting go does. The
/// chip stays at the pointer and leans with its speed; over a target it
/// shrinks to its icon. Let go, it flies into its Slot, shrinks
/// away when the Slot is removed, or flies back where it came from.
///
/// The system drag image is left empty while the ghost shows, so only one
/// thing moves with the pointer. The ghost draws in an overlay over the
/// window's content that takes no clicks and accepts no drops.
@MainActor
final class MenuDragGhost {
    enum Tone { case action, removal, blocked }

    /// The ghost on show, if a drag is under way.
    private(set) static var current: MenuDragGhost?

    private weak var window: NSWindow?
    private let overlay = Overlay()
    private let container = CALayer()
    private let chip = CALayer()
    private let iconLayer = CALayer()
    private let titleLayer = CATextLayer()
    private let label = CALayer()
    private let labelText = CATextLayer()
    private let titleWidth: CGFloat

    /// The chip's icon, in the window content's flipped coordinates.
    private(set) var position: CGPoint
    private var target: CGPoint
    private var home: CGPoint
    private var scale: CGFloat = 1
    private var scaleTarget: CGFloat = 1.04
    private var opacity: CGFloat = 1
    private var opacityTarget: CGFloat = 1
    private var tilt: CGFloat = 0
    /// Sideways, in points a second.
    private var velocity: CGFloat = 0
    private var isCompact = false
    /// The label goes over the chip where under it would leave the window,
    /// as over the remove well at the stage's foot.
    private var labelAbove = false
    private var phase = Phase.dragging
    /// Reads the pointer itself, once a frame: drag events reach a view
    /// later than the pointer moves, and not once for every frame.
    private let followsPointer: Bool
    /// Goes home when the button is up and nothing took the drop, for a
    /// drag whose source is not told.
    private let endsOnRelease: Bool
    private var releasedAt: TimeInterval?
    private var frames: DisplayFrames?
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private let onEnd: (() -> Void)?

    private enum Phase { case dragging, finishing }

    /// What `show` last showed; the drag asks again with every event.
    private struct Showing: Equatable {
        var text: String?
        var tone: Tone
        var compact: Bool
        var shrinks: Bool
    }
    private var showing: Showing?

    private init(window: NSWindow, icon: NSImage?, title: String, at point: CGPoint, followsPointer: Bool,
                 endsOnRelease: Bool, onEnd: (() -> Void)?) {
        self.window = window
        self.followsPointer = followsPointer
        self.endsOnRelease = endsOnRelease
        self.onEnd = onEnd
        position = point
        target = point
        home = point
        let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleWidth = ceil((title as NSString).size(withAttributes: [.font: titleFont]).width)
        build(icon: icon, title: title, titleFont: titleFont, appearance: window.effectiveAppearance,
              scale: window.backingScaleFactor)
    }

    /// Starts the ghost for a drag in `window`, from `screenPoint`. A ghost
    /// already on show ends first.
    @discardableResult
    static func begin(in window: NSWindow, icon: NSImage?, title: String, at screenPoint: NSPoint,
                      followsPointer: Bool = false, endsOnRelease: Bool = false, onEnd: (() -> Void)? = nil) -> MenuDragGhost? {
        current?.finish()
        guard let content = window.contentView else { return nil }
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        let ghost = MenuDragGhost(window: window, icon: icon, title: title, at: .zero,
                                  followsPointer: followsPointer, endsOnRelease: endsOnRelease, onEnd: onEnd)
        ghost.overlay.frame = content.bounds
        ghost.overlay.autoresizingMask = [.width, .height]
        content.addSubview(ghost.overlay, positioned: .above, relativeTo: nil)
        let point = ghost.overlay.convert(windowPoint, from: nil)
        ghost.position = point
        ghost.target = point
        ghost.home = point
        ghost.apply()
        ghost.start()
        current = ghost
        return ghost
    }

    // MARK: Driving

    func move(toScreen screenPoint: NSPoint) {
        guard phase == .dragging, let window else { return }
        target = overlay.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
    }

    /// What letting go here does: `label` under the chip in the tone's
    /// colour, nil for nothing. `compact` shows the chip as its icon, over a
    /// target; `shrinks` makes it smaller, over removal.
    func show(label text: String?, tone: Tone = .action, compact: Bool = false, shrinks: Bool = false) {
        let showing = Showing(text: text, tone: tone, compact: compact, shrinks: shrinks)
        guard phase == .dragging, showing != self.showing else { return }
        self.showing = showing
        scaleTarget = shrinks ? 0.85 : 1.04
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.18)
        if compact != isCompact {
            isCompact = compact
            layoutChip()
        }
        if let text {
            let font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
            labelText.string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white])
            let size = (text as NSString).size(withAttributes: [.font: font])
            let width = ceil(size.width), height = Self.labelHeight
            label.bounds = CGRect(x: 0, y: 0, width: width + 20, height: height)
            label.cornerRadius = height / 2
            labelText.frame = CGRect(x: 10, y: (height - ceil(size.height)) / 2, width: width + 1, height: ceil(size.height))
            label.backgroundColor = Self.colour(for: tone, appearance: overlay.effectiveAppearance).cgColor
            label.opacity = 1
            label.position = labelPosition(lowered: true)
        } else {
            label.opacity = 0
            label.position = labelPosition(lowered: false)
        }
        CATransaction.commit()
    }

    /// Ends the drag in a Slot: the chip flies to `screenPoint` and fades
    /// as it lands. Without a point it shrinks away where it is.
    func land(atScreen screenPoint: NSPoint?) {
        guard phase == .dragging else { return }
        if let screenPoint, let window {
            target = overlay.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
            scaleTarget = 0.9
        } else {
            scaleTarget = 0.6
        }
        finishing()
    }

    /// Ends the drag with nothing done: the chip flies back home.
    func cancel(toScreen screenPoint: NSPoint? = nil) {
        guard phase == .dragging else { return }
        if let screenPoint, let window {
            target = overlay.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        } else {
            target = home
        }
        scaleTarget = 0.9
        finishing()
    }

    private func finishing() {
        phase = .finishing
        opacityTarget = 0
        velocity = 0
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.15)
        label.opacity = 0
        titleLayer.opacity = 0
        CATransaction.commit()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { finish() }
    }

    private func finish() {
        frames = nil
        overlay.removeFromSuperview()
        if Self.current === self { Self.current = nil }
        onEnd?()
    }

    // MARK: Motion

    private func start() {
        lastTick = ProcessInfo.processInfo.systemUptime
        frames = DisplayFrames(of: overlay) { [weak self] in self?.tick() }
    }

    /// One frame of the display.
    func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(max(now - lastTick, 1 / 240), 1 / 20)
        lastTick = now
        if followsPointer, phase == .dragging {
            move(toScreen: NSEvent.mouseLocation)
            // Let go and nothing took the drop in a moment: back home.
            if endsOnRelease, NSEvent.pressedMouseButtons & 1 == 0 {
                if let releasedAt { if now - releasedAt > 0.25 { cancel() } } else { releasedAt = now }
            } else {
                releasedAt = nil
            }
        }
        func approach(_ value: CGFloat, _ goal: CGFloat, _ time: CGFloat) -> CGFloat {
            value + (goal - value) * (1 - exp(-CGFloat(dt) / time))
        }
        if phase == .dragging {
            velocity = approach(velocity, (target.x - position.x) / CGFloat(dt), 0.024)
            position = target
        } else {
            position = CGPoint(x: approach(position.x, target.x, 0.07), y: approach(position.y, target.y, 0.07))
        }
        scale = approach(scale, scaleTarget, 0.08)
        opacity = approach(opacity, opacityTarget, 0.06)
        tilt = approach(tilt, phase == .dragging ? max(-8, min(8, velocity / 115)) : 0, 0.1)
        apply()
        if phase == .finishing, opacity < 0.04 { finish() }
    }

    private func apply() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.position = position
        container.transform = CATransform3DMakeScale(scale, scale, 1)
        container.opacity = Float(opacity)
        chip.transform = CATransform3DMakeRotation(tilt * .pi / 180, 0, 0, 1)
        CATransaction.commit()
        let reach = (22 + 8 + Self.labelHeight) * max(scale, 1) + Self.labelMargin
        let above = position.y + reach > overlay.bounds.maxY
        if above != labelAbove {
            labelAbove = above
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.18)
            label.position = labelPosition(lowered: label.opacity > 0)
            CATransaction.commit()
        }
    }

    /// Where the label is, in the window content's flipped coordinates.
    var labelFrame: CGRect {
        guard let root = overlay.layer else { return .zero }
        return container.convert(label.frame, to: root)
    }

    // MARK: Drawing

    private func build(icon: NSImage?, title: String, titleFont: NSFont, appearance: NSAppearance, scale: CGFloat) {
        overlay.wantsLayer = true
        guard let root = overlay.layer else { return }
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        container.bounds = .zero
        root.addSublayer(container)

        chip.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        chip.cornerRadius = 14
        chip.cornerCurve = .continuous
        chip.backgroundColor = (dark ? NSColor(srgbRed: 44 / 255, green: 44 / 255, blue: 48 / 255, alpha: 0.94)
                                     : NSColor(srgbRed: 250 / 255, green: 250 / 255, blue: 252 / 255, alpha: 0.94)).cgColor
        chip.borderWidth = 0.5
        chip.borderColor = (dark ? NSColor(white: 1, alpha: 0.13) : NSColor(white: 0, alpha: 0.13)).cgColor
        // Lifted, but close enough that the label below stays clear of it.
        chip.shadowColor = NSColor.black.cgColor
        chip.shadowOpacity = dark ? 0.36 : 0.2
        chip.shadowRadius = 10
        chip.shadowOffset = CGSize(width: 0, height: 6)
        container.addSublayer(chip)

        iconLayer.contents = icon
        iconLayer.contentsGravity = .resizeAspect
        iconLayer.contentsScale = scale
        iconLayer.frame = CGRect(x: 6, y: 6, width: 32, height: 32)
        chip.addSublayer(iconLayer)

        titleLayer.string = NSAttributedString(string: title, attributes: [
            .font: titleFont, .foregroundColor: dark ? NSColor.white : NSColor(white: 0.11, alpha: 1)
        ])
        titleLayer.contentsScale = scale
        titleLayer.truncationMode = .end
        titleLayer.frame = CGRect(x: 47, y: 13, width: titleWidth + 2, height: 18)
        chip.addSublayer(titleLayer)

        label.cornerRadius = Self.labelHeight / 2
        label.cornerCurve = .continuous
        label.opacity = 0
        label.bounds = CGRect(x: 0, y: 0, width: 40, height: Self.labelHeight)
        label.shadowColor = NSColor.black.cgColor
        label.shadowOpacity = dark ? 0.35 : 0.18
        label.shadowRadius = 4
        label.shadowOffset = CGSize(width: 0, height: 2)
        labelText.contentsScale = scale
        label.addSublayer(labelText)
        container.addSublayer(label)
        layoutChip()
    }

    /// The chip: the icon alone when compact, else the icon and the name.
    private func layoutChip() {
        let width = isCompact ? 44 : 47 + titleWidth + 14
        chip.bounds = CGRect(x: 0, y: 0, width: width, height: 44)
        // The icon's centre sits on the pointer.
        chip.position = CGPoint(x: -22 + width / 2, y: 0)
        titleLayer.opacity = isCompact ? 0 : 1
        if label.opacity > 0 { label.position = labelPosition(lowered: true) }
    }

    static let labelHeight: CGFloat = 22
    /// The room the label keeps from the window's foot, past the stage's.
    static let labelMargin: CGFloat = 14

    /// The label centred under the chip, 8 points below it, or over it near
    /// the window's foot; a little nearer while it fades in or out, so it
    /// drops into place.
    private func labelPosition(lowered: Bool) -> CGPoint {
        let offset = 22 + (lowered ? 8 : 4) + Self.labelHeight / 2
        return CGPoint(x: chip.position.x, y: labelAbove ? -offset : offset)
    }

    private static func colour(for tone: Tone, appearance: NSAppearance) -> NSColor {
        var colour = NSColor.controlAccentColor
        appearance.performAsCurrentDrawingAppearance {
            switch tone {
            case .action: colour = (NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue)
            // The remove well's red, so the two say the same thing.
            case .removal: colour = NSColor(srgbRed: 229 / 255, green: 72 / 255, blue: 77 / 255, alpha: 1)
            case .blocked: colour = NSColor(srgbRed: 142 / 255, green: 142 / 255, blue: 147 / 255, alpha: 1)
            }
        }
        return colour
    }

    /// A Menu Item's icon on its tile, as the ghost carries it: a full-colour
    /// picture as it is, a symbol or template in the accent on a light tile.
    static func iconImage(_ icon: MenuItemIcon?, side: CGFloat = 32, appearance: NSAppearance) -> NSImage {
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let source = icon?.picture.flatMap { PackagePictures.image(of: $0, isDark: dark) }
        let isTemplate = icon?.picture?.isTemplate == true
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { bounds in
            var accent = NSColor.controlAccentColor
            appearance.performAsCurrentDrawingAppearance {
                accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
            }
            if let source, !isTemplate {
                RadialMenuView.pictureImage(source, side: side, tint: nil, opacity: 1).draw(in: bounds)
                return true
            }
            let tile = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: side * 0.24, yRadius: side * 0.24)
            NSGradient(starting: dark ? NSColor(white: 0.23, alpha: 1) : .white,
                       ending: dark ? NSColor(white: 0.17, alpha: 1) : NSColor(srgbRed: 0.94, green: 0.945, blue: 0.957, alpha: 1))?
                .draw(in: tile, angle: -90)
            (dark ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.1)).setStroke()
            tile.lineWidth = 0.5
            tile.stroke()
            let glyphSide = side * 0.62
            let glyphRect = NSRect(x: bounds.midX - glyphSide / 2, y: bounds.midY - glyphSide / 2,
                                   width: glyphSide, height: glyphSide)
            if let source, isTemplate {
                RadialMenuView.pictureImage(source, side: glyphSide, tint: accent, opacity: 1).draw(in: glyphRect)
            } else {
                let name = icon?.drawable.symbolName ?? "square.dashed"
                let configuration = NSImage.SymbolConfiguration(pointSize: glyphSide * 0.82, weight: .regular)
                    .applying(NSImage.SymbolConfiguration(paletteColors: [icon == nil ? .tertiaryLabelColor : accent]))
                if let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                    .withSymbolConfiguration(configuration) {
                    let fit = min(glyphSide / symbol.size.width, glyphSide / symbol.size.height, 1)
                    let size = NSSize(width: symbol.size.width * fit, height: symbol.size.height * fit)
                    symbol.draw(in: NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                                           width: size.width, height: size.height))
                }
            }
            return true
        }
    }

    /// Covers the window's content, takes no clicks and accepts no drops.
    private final class Overlay: NSView {
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Calls back before every frame of the display `view` is on, also while a
/// drag is tracked, until it is let go of. A window that is not shown gets no
/// frames; there it calls back 10 times a second, so that what waits for a
/// motion to end still hears of it.
@MainActor
final class DisplayFrames {
    private final class Target {
        private let onFrame: () -> Void
        private var last = ProcessInfo.processInfo.systemUptime
        init(onFrame: @escaping () -> Void) { self.onFrame = onFrame }
        @objc func frame() {
            last = ProcessInfo.processInfo.systemUptime
            onFrame()
        }
        @objc func frameIfNoneCame() {
            if ProcessInfo.processInfo.systemUptime - last > 0.09 { frame() }
        }
    }

    private let stop: () -> Void

    init(of view: NSView, onFrame: @escaping @MainActor () -> Void) {
        let target = Target { MainActor.assumeIsolated { onFrame() } }
        func timer(every interval: TimeInterval, _ action: Selector) -> Timer {
            let timer = Timer(timeInterval: interval, target: target, selector: action, userInfo: nil, repeats: true)
            for mode in [RunLoop.Mode.common, .eventTracking] { RunLoop.main.add(timer, forMode: mode) }
            return timer
        }
        if #available(macOS 14.0, *) {
            let link = view.displayLink(target: target, selector: #selector(Target.frame))
            for mode in [RunLoop.Mode.common, .eventTracking] { link.add(to: .main, forMode: mode) }
            let fallback = timer(every: 0.1, #selector(Target.frameIfNoneCame))
            stop = { link.invalidate(); fallback.invalidate() }
        } else {
            let rate = view.window?.screen?.maximumFramesPerSecond ?? 60
            let frames = timer(every: 1 / Double(max(rate, 60)), #selector(Target.frame))
            stop = { frames.invalidate() }
        }
    }

    deinit { stop() }
}
