import Foundation

public enum PageSizing {
    public static let resizablePages = PluginInterfaceMember.behaviour("resizable_pages")
    public static let adaptiveGridColumns = PluginInterfaceMember.behaviour("adaptive_grid_columns")

    public static let behaviours = ["resizable_pages", "adaptive_grid_columns"]

    public static let members: [PluginInterfaceMember] = behaviours.map(PluginInterfaceMember.behaviour)

    public static let minimumWidths: ClosedRange<Double> = 440...1_200
    public static let minimumHeights: ClosedRange<Double> = 120...900
    public static let defaultMinimumHeight: Double = 160

    public static let adaptiveColumns = 2...24
    public static let minimumCellSizes: ClosedRange<Double> = 32...128
    public static let defaultMinimumCellSize: Double = 48
    public static let defaultItemsWidth: Double = 416

    public static func columns(fitting width: Double, minimumCellSize: Double) -> Int {
        let fitting = Int((width / minimumCellSize).rounded(.down))
        return min(max(fitting, adaptiveColumns.lowerBound), adaptiveColumns.upperBound)
    }
}

public struct PluginPageResizing: Equatable {
    public let minimumWidth: Double
    public let minimumHeight: Double

    public init(minimumWidth: Double = PageSizing.minimumWidths.lowerBound,
                minimumHeight: Double = PageSizing.defaultMinimumHeight) {
        self.minimumWidth = minimumWidth
        self.minimumHeight = minimumHeight
    }

    static func parse(_ value: JSONValue?, page id: String) throws -> PluginPageResizing? {
        let name = "The page \(id)'s resizable"
        switch value {
        case nil, .bool(false)?:
            return nil
        case .bool(true)?:
            return PluginPageResizing()
        case let declared? where declared.isObject:
            let members = try PluginPage.object(declared, name, allowed: ["min_width", "min_height"])
            return PluginPageResizing(
                minimumWidth: try PluginPage.number(members["min_width"], "\(name) min_width", in: PageSizing.minimumWidths)
                    ?? PageSizing.minimumWidths.lowerBound,
                minimumHeight: try PluginPage.number(members["min_height"], "\(name) min_height", in: PageSizing.minimumHeights)
                    ?? PageSizing.defaultMinimumHeight)
        default:
            throw PluginPage.violation("\(name) is neither true, false nor an object")
        }
    }
}

private extension JSONValue {
    var isObject: Bool {
        if case .object = self { return true }
        return false
    }
}
