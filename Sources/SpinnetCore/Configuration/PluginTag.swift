import Foundation

public enum PluginTag: String, CaseIterable, Sendable, Codable {
    case window
    case media
    case apps
    case text
    case clipboard
    case files
    case browser
    case developer
    case system

    public static let maximumDeclaredTags = 3
    public static let maximumLength = 32

    public var title: String { rawValue.capitalized }

    public static func isWellFormed(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= maximumLength else { return false }
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        return parts.allSatisfy { part in
            !part.isEmpty && part.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) }
        }
    }

    static func parsing(_ value: JSONValue) throws -> [String] {
        let shape = "tags must be a list of at most \(maximumDeclaredTags) Plugin Tags, each lower-case letters "
            + "and digits joined by single hyphens, at most \(maximumLength) characters, such as window or media"
        guard case .array(let items) = value else { throw ConfigurationError.invalidManifest(shape) }
        var tags: [String] = []
        for item in items {
            guard case .string(let tag) = item, isWellFormed(tag) else {
                throw ConfigurationError.invalidManifest(shape)
            }
            guard !tags.contains(tag) else {
                throw ConfigurationError.invalidManifest("tags names \(tag) more than once")
            }
            tags.append(tag)
        }
        guard tags.count <= maximumDeclaredTags else {
            throw ConfigurationError.invalidManifest(
                "tags names \(tags.count) Plugin Tags; a Plugin declares at most \(maximumDeclaredTags)")
        }
        return tags
    }
}
