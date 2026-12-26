import AppKit

struct PluginPanelScreen: Equatable {
    var frame: NSRect
    var visible: NSRect

    static func current() -> [PluginPanelScreen] {
        NSScreen.screens.map { PluginPanelScreen(frame: $0.frame, visible: $0.usableFrame) }
    }
}

struct PluginPanelGeometry: Equatable, Codable {
    var frame: NSRect
    var isUserSized: Bool
}

struct PluginPanelLayout: Equatable {
    static let pointerGap: CGFloat = 12
    static let screenMargin: CGFloat = 8
    static let minimumSize = NSSize(width: 440, height: 120)
    static let fallbackScreen = PluginPanelScreen(frame: NSRect(x: 0, y: 0, width: 1440, height: 900),
                                                  visible: NSRect(x: 0, y: 0, width: 1440, height: 900))

    private(set) var frame: NSRect
    private(set) var followsContent: Bool
    private var top: CGFloat

    var geometry: PluginPanelGeometry { PluginPanelGeometry(frame: frame, isUserSized: !followsContent) }

    static func opening(contentSize: NSSize, pointer: NSPoint, screens: [PluginPanelScreen],
                        restoring pinned: PluginPanelGeometry?, minimumSize: NSSize = minimumSize,
                        resizableMinimum: NSSize? = nil) -> PluginPanelLayout {
        let screens = screens.isEmpty ? [fallbackScreen] : screens
        if let pinned, pinned.isUserSized {
            let size = NSSize(width: max(pinned.frame.width, minimumSize.width),
                              height: max(pinned.frame.height, minimumSize.height))
            let frame = constrain(NSRect(origin: pinned.frame.origin, size: size), to: screens)
            return PluginPanelLayout(frame: frame, followsContent: false, top: frame.maxY)
        }
        let follows = !widerThanContent(resizableMinimum, contentSize.width)
        let size = follows ? contentSize : atLeast(contentSize, resizableMinimum!)
        if let pinned {
            let placed = NSRect(x: pinned.frame.minX, y: pinned.frame.maxY - size.height,
                                width: size.width, height: size.height)
            let frame = constrain(placed, to: screens)
            return PluginPanelLayout(frame: frame, followsContent: follows, top: frame.maxY)
        }
        let screen = screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? screens[0]
        let topLeft = besidePointer(size: size, pointer: pointer, visible: screen.visible)
        let frame = constrain(NSRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height),
                              to: [screen])
        return PluginPanelLayout(frame: frame, followsContent: follows, top: frame.maxY)
    }

    private static func widerThanContent(_ minimum: NSSize?, _ width: CGFloat) -> Bool {
        guard let minimum else { return false }
        return minimum.width > width
    }

    private static func atLeast(_ size: NSSize, _ minimum: NSSize) -> NSSize {
        NSSize(width: max(size.width, minimum.width), height: max(size.height, minimum.height))
    }

    static func besidePointer(size: NSSize, pointer: NSPoint, visible: NSRect) -> NSPoint {
        let x = min(max(pointer.x - size.width / 2, visible.minX + screenMargin),
                    visible.maxX - size.width - screenMargin)
        var top = min(pointer.y - pointerGap, visible.maxY - screenMargin)
        if top - size.height < visible.minY + screenMargin {
            top = min(visible.minY + screenMargin + size.height, visible.maxY - screenMargin)
        }
        return NSPoint(x: x, y: top)
    }

    static func constrain(_ frame: NSRect, to screens: [PluginPanelScreen]) -> NSRect {
        let screens = screens.isEmpty ? [fallbackScreen] : screens
        if screens.contains(where: { $0.visible.contains(frame) }) { return frame }
        let area = { (screen: PluginPanelScreen) -> CGFloat in
            let overlap = screen.visible.intersection(frame)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        let best = screens.max { area($0) < area($1) }!
        let visible = area(best) > 0 ? best.visible : screens[0].visible
        let room = visible.insetBy(dx: screenMargin, dy: screenMargin)
        let width = min(frame.width, room.width), height = min(frame.height, room.height)
        let x = min(max(frame.minX, room.minX), room.maxX - width)
        let y = min(max(frame.minY, room.minY), room.maxY - height)
        return NSRect(x: x, y: y, width: width, height: height)
    }

    mutating func contentSizeChanged(to size: NSSize, screens: [PluginPanelScreen]) {
        guard followsContent else { return }
        let screens = screens.isEmpty ? [Self.fallbackScreen] : screens
        let placed = NSRect(x: frame.minX, y: top - size.height, width: size.width, height: size.height)
        let screen = screens.max { overlap($0, placed) < overlap($1, placed) } ?? screens[0]
        let bottom = screen.visible.minY + Self.screenMargin
        frame = NSRect(x: placed.minX, y: max(placed.minY, bottom), width: size.width, height: size.height)
    }

    mutating func hold(resizableMinimum minimum: NSSize, screens: [PluginPanelScreen]) {
        guard followsContent, Self.widerThanContent(minimum, frame.width) else { return }
        followsContent = false
        let size = Self.atLeast(frame.size, minimum)
        frame = Self.constrain(NSRect(x: frame.minX, y: top - size.height, width: size.width, height: size.height),
                               to: screens)
        top = frame.maxY
    }

    mutating func userBeganResizing() {
        followsContent = false
    }

    mutating func followContent(of size: NSSize, screens: [PluginPanelScreen]) {
        followsContent = true
        top = frame.maxY
        contentSizeChanged(to: size, screens: screens)
    }

    mutating func userResized(to newFrame: NSRect, minimumSize: NSSize = minimumSize) {
        followsContent = false
        let size = NSSize(width: max(newFrame.width, minimumSize.width),
                          height: max(newFrame.height, minimumSize.height))
        frame = NSRect(x: newFrame.minX, y: newFrame.maxY - size.height, width: size.width, height: size.height)
        top = frame.maxY
    }

    mutating func moved(to newFrame: NSRect) {
        frame = newFrame
        top = newFrame.maxY
    }

    mutating func screensChanged(_ screens: [PluginPanelScreen]) {
        frame = Self.constrain(frame, to: screens)
        top = frame.maxY
    }

    private func overlap(_ screen: PluginPanelScreen, _ rect: NSRect) -> CGFloat {
        let overlap = screen.visible.intersection(rect)
        return overlap.isNull ? 0 : overlap.width * overlap.height
    }
}
