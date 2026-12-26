import CoreGraphics
import Foundation

public struct RadialMenuLayout: Equatable {
    public static let defaultOverlayPadding: CGFloat = 28

    public let itemCount: Int
    public let innerRadius: CGFloat
    public let outerRadius: CGFloat
    public let itemCenterRadius: CGFloat

    public init(
        itemCount: Int,
        innerRadius: CGFloat = 38,
        outerRadius: CGFloat = 142,
        itemCenterRadius: CGFloat? = nil
    ) {
        precondition(itemCount > 0, "A Menu must contain at least one Menu Item")
        precondition(innerRadius >= 0 && outerRadius > innerRadius, "Menu radii are invalid")
        self.itemCount = itemCount
        self.innerRadius = innerRadius
        self.outerRadius = outerRadius
        self.itemCenterRadius = itemCenterRadius ?? (innerRadius + outerRadius) / 2
    }

    public var contentDiameter: CGFloat {
        (outerRadius + Self.defaultOverlayPadding) * 2
    }

    public func hitTest(point: CGPoint, center: CGPoint) -> Int? {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let distance = hypot(dx, dy)
        guard distance >= innerRadius, distance <= outerRadius else {
            return nil
        }

        return itemIndex(inDirectionOf: point, center: center)
    }

    public func itemIndex(inDirectionOf point: CGPoint, center: CGPoint) -> Int {
        let dx = point.x - center.x
        let dy = point.y - center.y
        var clockwiseFromTop = (.pi / 2) - atan2(dy, dx)
        if clockwiseFromTop < 0 {
            clockwiseFromTop += 2 * .pi
        }
        let itemIndex = Int(floor((clockwiseFromTop / (2 * .pi)) * CGFloat(itemCount) + 0.5))
        return itemIndex % itemCount
    }

    /// Reserves the same space for every Alternate Ring, regardless of which
    /// Slot opens it, so neither the window nor the Menu moves during a gesture.
    public var alternateRingOuterRadius: CGFloat { outerRadius * 1.55 }
    public var alternateRingPadding: CGFloat {
        alternateRingOuterRadius - outerRadius + Self.defaultOverlayPadding
    }

    public func fittingAlternateRing(in visibleFrame: CGRect) -> RadialMenuLayout {
        let availableRadius = max(0.01, min(visibleFrame.width, visibleFrame.height) / 2
                                  - Self.defaultOverlayPadding - 0.01)
        let scale = min(1, availableRadius / alternateRingOuterRadius)
        guard scale < 1 else { return self }
        return RadialMenuLayout(itemCount: itemCount, innerRadius: innerRadius * scale,
                                outerRadius: outerRadius * scale, itemCenterRadius: itemCenterRadius * scale)
    }

    public func alternateRing(itemIndex: Int, actionCount: Int) -> AlternateRingLayout? {
        guard (0..<itemCount).contains(itemIndex), actionCount > 0 else { return nil }
        return AlternateRingLayout(menu: self, itemIndex: itemIndex, actionCount: actionCount)
    }

    public func itemCenter(index: Int, center: CGPoint) -> CGPoint {
        precondition((0..<itemCount).contains(index), "Menu Item index is out of range")
        let step = (2 * CGFloat.pi) / CGFloat(itemCount)
        let angle = (CGFloat.pi / 2) - CGFloat(index) * step
        return CGPoint(
            x: center.x + cos(angle) * itemCenterRadius,
            y: center.y + sin(angle) * itemCenterRadius
        )
    }

    public func constrainedCenter(
        for preferredCenter: CGPoint,
        in visibleFrame: CGRect,
        padding: CGFloat = Self.defaultOverlayPadding
    ) -> CGPoint {
        precondition(padding >= 0, "Menu padding cannot be negative")
        let margin = outerRadius + padding
        let minimumX = visibleFrame.minX + margin
        let maximumX = visibleFrame.maxX - margin
        let minimumY = visibleFrame.minY + margin
        let maximumY = visibleFrame.maxY - margin

        func clamp(_ value: CGFloat, minimum: CGFloat, maximum: CGFloat, midpoint: CGFloat) -> CGFloat {
            guard minimum <= maximum else { return midpoint }
            return min(max(value, minimum), maximum)
        }

        return CGPoint(
            x: clamp(preferredCenter.x, minimum: minimumX, maximum: maximumX, midpoint: visibleFrame.midX),
            y: clamp(preferredCenter.y, minimum: minimumY, maximum: maximumY, midpoint: visibleFrame.midY)
        )
    }

    public func overlayFrame(
        for preferredCenter: CGPoint,
        in visibleFrame: CGRect,
        padding: CGFloat = Self.defaultOverlayPadding
    ) -> CGRect {
        let center = constrainedCenter(for: preferredCenter, in: visibleFrame, padding: padding)
        let radius = outerRadius + padding
        return CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        )
    }
}

public struct AlternateRingLayout: Equatable {
    public let innerRadius: CGFloat
    public let outerRadius: CGFloat
    public let actionCount: Int
    public let centerAngle: CGFloat
    public let span: CGFloat

    fileprivate init(menu: RadialMenuLayout, itemIndex: Int, actionCount: Int) {
        innerRadius = menu.outerRadius
        outerRadius = menu.alternateRingOuterRadius
        self.actionCount = actionCount
        centerAngle = CGFloat(itemIndex) * 2 * .pi / CGFloat(menu.itemCount)
        span = min(2 * .pi, max(2 * .pi / CGFloat(menu.itemCount), CGFloat(actionCount) * 0.55))
    }

    public func angleRange(for index: Int) -> ClosedRange<CGFloat> {
        precondition((0..<actionCount).contains(index), "Alternate Action index is out of range")
        let step = span / CGFloat(actionCount)
        let start = centerAngle - span / 2 + CGFloat(index) * step
        return start...(start + step)
    }

    public func actionCenter(index: Int, center: CGPoint) -> CGPoint {
        let range = angleRange(for: index)
        let angle = (range.lowerBound + range.upperBound) / 2
        let radius = (innerRadius + outerRadius) / 2
        return CGPoint(x: center.x + sin(angle) * radius, y: center.y + cos(angle) * radius)
    }

    public func hitTest(point: CGPoint, center: CGPoint) -> Int? {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let distance = hypot(dx, dy)
        guard distance > innerRadius, distance <= outerRadius else { return nil }
        let angle = atan2(dx, dy)
        let relative = atan2(sin(angle - centerAngle), cos(angle - centerAngle))
        guard relative >= -span / 2, relative < span / 2 else { return nil }
        return min(Int((relative + span / 2) / span * CGFloat(actionCount)), actionCount - 1)
    }
}
