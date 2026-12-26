import Foundation

public enum PagePresentation {
    public static let componentStyle = PluginInterfaceMember.behaviour("component_style")
    public static let itemIcons = PluginInterfaceMember.behaviour("item_icons")
    public static let hostLoadedImages = PluginInterfaceMember.behaviour("host_loaded_images")

    public static let componentKinds = ["column", "icon", "image", "progress"]
    public static let behaviours = ["component_style", "item_icons", "host_loaded_images"]

    public static let members: [PluginInterfaceMember] =
        componentKinds.map(PluginInterfaceMember.viewComponent) + behaviours.map(PluginInterfaceMember.behaviour)

    public static let maximumColumnChildren = 8
    public static let maximumContainerDepth = 3
    public static let fontSizes: ClosedRange<Double> = 9...40
    public static let paddings: ClosedRange<Double> = 0...24
    public static let cornerRadii: ClosedRange<Double> = 0...16
    public static let iconSizes: ClosedRange<Double> = 10...64
    public static let defaultIconSize: Double = 16
    public static let imageSides: ClosedRange<Double> = 16...424
    public static let maximumSymbolNameLength = 64
    public static let maximumResourcePathLength = 256
    public static let maximumImageAddressLength = 2_048
    public static let maximumStatusLength = 256
    public static let stages = 2...8
}

public indirect enum PluginPageColor: Equatable {
    public enum Name: String, CaseIterable, Equatable {
        case primary, secondary, tertiary, accent
        case blue, indigo, purple, pink, red, orange, yellow, green, teal, gray
    }

    case rgb(red: Double, green: Double, blue: Double, alpha: Double)
    case named(Name)
    case appearance(light: PluginPageColor, dark: PluginPageColor)

    init(parsing value: JSONValue, _ name: String) throws {
        switch value {
        case .string(let text):
            self = try Self.single(text, name)
        case .object:
            let members = try PluginPage.object(value, name, allowed: ["light", "dark"])
            guard case .string(let light)? = members["light"], case .string(let dark)? = members["dark"] else {
                throw PluginPage.violation("\(name) gives both light and dark as colours")
            }
            self = .appearance(light: try Self.single(light, "\(name)'s light"), dark: try Self.single(dark, "\(name)'s dark"))
        default:
            throw PluginPage.violation("\(name) is not a colour")
        }
    }

    private static func single(_ text: String, _ name: String) throws -> PluginPageColor {
        if let named = Name(rawValue: text) { return .named(named) }
        let hex = text.hasPrefix("#") ? String(text.dropFirst()) : ""
        guard hex.count == 6 || hex.count == 8, hex.allSatisfy(\.isHexDigit), let value = UInt64(hex, radix: 16) else {
            throw PluginPage.violation("\(name) must be #RRGGBB, #RRGGBBAA or one of "
                + Name.allCases.map(\.rawValue).joined(separator: ", "))
        }
        let full = hex.count == 6 ? value << 8 | 0xFF : value
        func channel(_ shift: UInt64) -> Double { Double((full >> shift) & 0xFF) / 255 }
        return .rgb(red: channel(24), green: channel(16), blue: channel(8), alpha: channel(0))
    }
}

public enum PluginPageFontWeight: String, CaseIterable, Equatable {
    case regular, medium, semibold, bold
}

public struct PluginPageStyle: Equatable {
    public enum Member: String, CaseIterable {
        case color, background
        case fontSize = "font_size"
        case fontWeight = "font_weight"
        case monospacedDigits = "monospaced_digits"
        case padding
        case cornerRadius = "corner_radius"
    }

    public var color: PluginPageColor?
    public var background: PluginPageColor?
    public var fontSize: Double?
    public var fontWeight: PluginPageFontWeight?
    public var monospacedDigits = false
    public var padding: Double?
    public var cornerRadius: Double?

    public init() {}

    public static func members(of kind: String) -> [Member] {
        switch kind {
        case "text": return [.color, .background, .fontSize, .fontWeight, .monospacedDigits, .padding, .cornerRadius]
        case "row", "column": return [.background, .padding, .cornerRadius]
        case "image": return [.background, .cornerRadius]
        case "icon", "progress": return [.color]
        default: return []
        }
    }

    static func parse(_ members: [String: JSONValue], kind: String, id: String,
                      permits: (PluginInterfaceMember) -> Bool) throws -> PluginPageStyle? {
        guard let value = members["style"] else { return nil }
        guard permits(PagePresentation.componentStyle) else {
            throw PluginPage.violation("The \(kind) \(id) has unknown member style")
        }
        let name = "The \(kind) \(id)'s style"
        let fields = try PluginPage.object(value, name, allowed: Set(Self.members(of: kind).map(\.rawValue)))
        var style = PluginPageStyle()
        style.color = try fields["color"].map { try PluginPageColor(parsing: $0, "\(name)'s color") }
        style.background = try fields["background"].map { try PluginPageColor(parsing: $0, "\(name)'s background") }
        style.fontSize = try fields["font_size"].map { try number($0, "\(name)'s font_size", in: PagePresentation.fontSizes) }
        if let weight = fields["font_weight"] {
            guard case .string(let text) = weight, let parsed = PluginPageFontWeight(rawValue: text) else {
                throw PluginPage.violation("\(name)'s font_weight must be one of "
                    + PluginPageFontWeight.allCases.map(\.rawValue).joined(separator: ", "))
            }
            style.fontWeight = parsed
        }
        style.monospacedDigits = try PluginPage.flag(fields["monospaced_digits"], "\(name)'s monospaced_digits")
        style.padding = try fields["padding"].map { try number($0, "\(name)'s padding", in: PagePresentation.paddings) }
        style.cornerRadius = try fields["corner_radius"].map {
            try number($0, "\(name)'s corner_radius", in: PagePresentation.cornerRadii)
        }
        return style
    }

    static func number(_ value: JSONValue, _ name: String, in range: ClosedRange<Double>) throws -> Double {
        guard case .number(let number) = value, range.contains(number) else {
            throw PluginPage.violation("\(name) is not a number from \(format(range.lowerBound)) to \(format(range.upperBound))")
        }
        return number
    }

    static func format(_ number: Double) -> String {
        number.rounded() == number ? String(Int(number)) : String(number)
    }
}

public struct PluginPageStack: Equatable {
    public enum Axis: Equatable { case horizontal, vertical }

    public let id: String
    public let axis: Axis
    public let content: [PluginPageComponent]
    public let style: PluginPageStyle?

    public init(id: String, axis: Axis, content: [PluginPageComponent], style: PluginPageStyle? = nil) {
        self.id = id
        self.axis = axis
        self.content = content
        self.style = style
    }
}

public struct PluginPageText: Equatable {
    public let id: String
    public let title: String?
    public let text: String
    public let style: PluginPageStyle?
    public let isOutput: Bool

    public let binding: PluginSourceBinding?
    public init(id: String, title: String? = nil, text: String, style: PluginPageStyle? = nil, binding: PluginSourceBinding? = nil, isOutput: Bool = false) {
        self.isOutput = isOutput
        self.binding = binding
        self.id = id
        self.title = title
        self.text = text
        self.style = style
    }
}

public struct PluginPageSymbol: Equatable, Hashable {
    public let name: String

    public init(name: String) { self.name = name }

    static func isValid(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= PagePresentation.maximumSymbolNameLength,
              !name.hasPrefix("."), !name.hasSuffix("."), !name.contains("..") else { return false }
        return name.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." }
    }
}

public enum PluginPageIconSource: Equatable, Hashable {
    case symbol(String)
    case app(bundleIdentifier: String, fallbackSymbol: String?)

    init(parsing value: JSONValue?, _ name: String) throws {
        let fields = try PluginPage.object(value ?? .null, name, allowed: ["app", "symbol"])
        if let app = fields["app"] {
            guard case .string(let identifier) = app, AppBundleIdentifier.isPlausible(identifier) else {
                throw PluginPage.violation("\(name) names an App by bundle identifier, with dot-separated parts "
                    + "containing ASCII letters, digits or hyphens, at most 255 characters")
            }
            let fallback = try fields["symbol"].map { try Self.parseSymbol($0, name) }
            self = .app(bundleIdentifier: identifier, fallbackSymbol: fallback)
        } else {
            self = .symbol(try Self.parseSymbol(fields["symbol"], name))
        }
    }

    private static func parseSymbol(_ value: JSONValue?, _ name: String) throws -> String {
        guard case .string(let symbol)? = value, PluginPageSymbol.isValid(symbol) else {
            throw PluginPage.violation("\(name) names a system symbol such as cpu or memorychip, "
                + "in lower-case letters, digits and dots, at most \(PagePresentation.maximumSymbolNameLength) characters")
        }
        return symbol
    }
}

public enum PluginImageSource: Equatable, Hashable {
    case resource(String)
    case url(URL)

    init(parsing value: JSONValue?, _ name: String) throws {
        let fields = try PluginPage.object(value ?? .null, name, allowed: ["resource", "url"])
        switch (fields["resource"], fields["url"]) {
        case (.string(let path)?, nil):
            guard Self.isValidResourcePath(path) else {
                throw PluginPage.violation("\(name)'s resource must be a relative path inside the package to a "
                    + ".png, .jpg or .jpeg file, without . or .. parts, at most \(PagePresentation.maximumResourcePathLength) characters")
            }
            self = .resource(path)
        case (nil, .string(let address)?):
            guard address.count <= PagePresentation.maximumImageAddressLength, let url = URL(string: address),
                  HTTPSDestination.host(of: url) != nil, url.fragment == nil else {
                throw PluginPage.violation("\(name)'s url must be an https address without a user, password, port or "
                    + "fragment, at most \(PagePresentation.maximumImageAddressLength) characters")
            }
            self = .url(url)
        default:
            throw PluginPage.violation("\(name) gives either a resource or a url")
        }
    }

    static func isValidResourcePath(_ path: String, extensions: Set<String> = ["png", "jpg", "jpeg"]) -> Bool {
        guard !path.isEmpty, path.count <= PagePresentation.maximumResourcePathLength, !path.hasPrefix("/"),
              !path.contains("\\"), !path.contains("\0") else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".") }) else { return false }
        return extensions.contains((path as NSString).pathExtension.lowercased())
    }

    public var host: String? {
        if case .url(let url) = self { return HTTPSDestination.host(of: url) }
        return nil
    }
}

public struct PluginPageIcon: Equatable {
    public let id: String
    public let source: PluginPageIconSource
    public let label: String?
    public let size: Double
    public let style: PluginPageStyle?

    init(parsing value: JSONValue, permits: (PluginInterfaceMember) -> Bool) throws {
        let members = try PluginPage.object(value, "An icon", allowed: ["kind", "id", "source", "label", "size", "style"])
        let id = try PluginPage.identifier(members["id"], "An icon's id")
        self.id = id
        source = try PluginPageIconSource(parsing: members["source"], "The icon \(id)'s source")
        label = try members["label"].map { try PluginPage.text($0, "The icon \(id)'s label", maximum: CollectionsContract.maximumTitleLength) }
        size = try members["size"].map { try PluginPageStyle.number($0, "The icon \(id)'s size", in: PagePresentation.iconSizes) }
            ?? PagePresentation.defaultIconSize
        style = try PluginPageStyle.parse(members, kind: "icon", id: id, permits: permits)
    }
}

public struct PluginPageImage: Equatable {
    public enum Fit: String, CaseIterable, Equatable {
        case fit
        case fill
    }

    public let id: String
    public let source: PluginImageSource
    public let label: String
    public let width: Double
    public let height: Double
    public let fit: Fit
    public let style: PluginPageStyle?

    init(parsing value: JSONValue, permits: (PluginInterfaceMember) -> Bool) throws {
        let members = try PluginPage.object(value, "An image", allowed: [
            "kind", "id", "source", "label", "width", "height", "fit", "style"
        ])
        let id = try PluginPage.identifier(members["id"], "An image's id")
        self.id = id
        source = try PluginImageSource(parsing: members["source"], "The image \(id)'s source")
        label = try PluginPage.text(members["label"], "The image \(id)'s label", maximum: CollectionsContract.maximumTitleLength)
        guard let width = members["width"], let height = members["height"] else {
            throw PluginPage.violation("The image \(id) gives its width and height, so the page does not move as it loads")
        }
        self.width = try PluginPageStyle.number(width, "The image \(id)'s width", in: PagePresentation.imageSides)
        self.height = try PluginPageStyle.number(height, "The image \(id)'s height", in: PagePresentation.imageSides)
        if let declared = members["fit"] {
            guard case .string(let name) = declared, let fit = Fit(rawValue: name) else {
                throw PluginPage.violation("The image \(id)'s fit must be fit or fill")
            }
            self.fit = fit
        } else {
            fit = .fit
        }
        style = try PluginPageStyle.parse(members, kind: "image", id: id, permits: permits)
    }

    public var request: PageImageRequest {
        PageImageRequest(source: source, maximumPixelSize: Int((max(width, height) * 2).rounded(.up)))
    }
}

public struct PageImageRequest: Equatable, Hashable {
    public let source: PluginImageSource
    public let maximumPixelSize: Int

    public init(source: PluginImageSource, maximumPixelSize: Int) {
        self.source = source
        self.maximumPixelSize = maximumPixelSize
    }
}

public struct PluginPageProgress: Equatable {
    public enum State: String, CaseIterable, Equatable {
        case running, cancelling, succeeded, failed, cancelled
    }

    public struct Stage: Equatable {
        public let id: String
        public let title: String
    }

    public let id: String
    public let title: String?
    public let value: Double?
    public let status: String?
    public let stages: [Stage]
    public let stage: String?
    public let state: State
    public let cancel: (id: String, title: String)?
    public let style: PluginPageStyle?

    public static func == (lhs: PluginPageProgress, rhs: PluginPageProgress) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.value == rhs.value && lhs.status == rhs.status
            && lhs.stages == rhs.stages && lhs.stage == rhs.stage && lhs.state == rhs.state
            && lhs.cancel?.id == rhs.cancel?.id && lhs.cancel?.title == rhs.cancel?.title && lhs.style == rhs.style
    }

    init(parsing value: JSONValue, permits: (PluginInterfaceMember) -> Bool) throws {
        let members = try PluginPage.object(value, "A progress component", allowed: [
            "kind", "id", "title", "value", "status", "stages", "stage", "state", "cancel", "style"
        ])
        let id = try PluginPage.identifier(members["id"], "A progress component's id")
        self.id = id
        title = try members["title"].map { try PluginPage.text($0, "The progress \(id)'s title", maximum: CollectionsContract.maximumTitleLength) }
        self.value = try members["value"].map { try PluginPageStyle.number($0, "The progress \(id)'s value", in: 0...1) }
        status = try members["status"].map {
            try PluginPage.text($0, "The progress \(id)'s status", allowsBlank: true, maximum: PagePresentation.maximumStatusLength)
        }
        if let declared = members["stages"] {
            let parsed = try PluginPage.array(declared, "The progress \(id)'s stages", minimum: PagePresentation.stages.lowerBound,
                                              maximum: PagePresentation.stages.upperBound).map { value -> Stage in
                let fields = try PluginPage.object(value, "A stage of \(id)", allowed: ["id", "title"])
                let stage = try PluginPage.identifier(fields["id"], "A stage of \(id)'s id")
                return Stage(id: stage, title: try PluginPage.text(fields["title"], "The stage \(stage)'s title",
                                                                  maximum: CollectionsContract.maximumTitleLength))
            }
            guard Set(parsed.map(\.id)).count == parsed.count else {
                throw PluginPage.violation("The progress \(id) has two stages with one ID")
            }
            stages = parsed
        } else {
            stages = []
        }
        stage = try members["stage"].map { try PluginPage.identifier($0, "The progress \(id)'s stage") }
        if let stage, !stages.contains(where: { $0.id == stage }) {
            throw PluginPage.violation("The progress \(id)'s stage names \(stage), which is not one of its stages")
        }
        if let declared = members["state"] {
            guard case .string(let name) = declared, let state = State(rawValue: name) else {
                throw PluginPage.violation("The progress \(id)'s state must be one of "
                    + State.allCases.map(\.rawValue).joined(separator: ", "))
            }
            self.state = state
        } else {
            state = .running
        }
        if let declared = members["cancel"] {
            let fields = try PluginPage.object(declared, "The progress \(id)'s cancel", allowed: ["id", "title"])
            let action = try PluginPage.identifier(fields["id"], "The progress \(id)'s cancel id")
            cancel = (action, try fields["title"].map { try PluginPage.text($0, "The progress \(id)'s cancel title") } ?? "Cancel")
        } else {
            cancel = nil
        }
        style = try PluginPageStyle.parse(members, kind: "progress", id: id, permits: permits)
    }

    public var offersCancel: Bool { cancel != nil && state == .running }

    public enum StageState: Equatable { case done, current, failed, pending }

    public func state(of stage: Stage) -> StageState {
        guard let index = stages.firstIndex(of: stage) else { return .pending }
        if state == .succeeded { return .done }
        guard let current = self.stage.flatMap({ id in stages.firstIndex { $0.id == id } }) else { return .pending }
        if index < current { return .done }
        if index > current { return .pending }
        return state == .failed || state == .cancelled ? .failed : .current
    }

    public var accessibilityValue: String {
        var parts: [String] = []
        if let stage, let found = stages.first(where: { $0.id == stage }),
           let index = stages.firstIndex(of: found) {
            parts.append("\(found.title), stage \(index + 1) of \(stages.count)")
        }
        if let status, !status.isEmpty { parts.append(status) }
        switch state {
        case .running: if let value { parts.append("\(Int((value * 100).rounded())) percent") } else { parts.append("In progress") }
        case .cancelling: parts.append("Cancelling")
        case .succeeded: parts.append("Done")
        case .failed: parts.append("Failed")
        case .cancelled: parts.append("Cancelled")
        }
        return parts.joined(separator: ", ")
    }
}
