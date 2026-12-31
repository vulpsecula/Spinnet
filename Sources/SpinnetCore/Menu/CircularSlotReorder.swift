import Foundation

public struct CircularSlotReorder {
    public enum Direction { case clockwise, counterclockwise }
    public let direction: Direction
    public let order: [Int]

    public init(count: Int, source: Int, target: Int, preferredDirection: Direction = .clockwise, swapping: Bool = false) {
        precondition(count > 0 && (0..<count).contains(source) && (0..<count).contains(target))
        let clockwise = (target - source + count) % count
        let counterclockwise = (source - target + count) % count
        direction = clockwise == counterclockwise ? preferredDirection
            : clockwise < counterclockwise ? .clockwise : .counterclockwise
        var indices = Array(0..<count)
        if swapping {
            indices.swapAt(source, target)
            order = indices
            return
        }
        let step = direction == .clockwise ? 1 : -1
        var vacancy = source
        while vacancy != target {
            let next = (vacancy + step + count) % count
            indices[vacancy] = next
            vacancy = next
        }
        indices[target] = source
        order = indices
    }
}
