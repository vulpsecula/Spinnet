import Foundation

public struct HostText: Equatable, Hashable, Sendable {
    public let key: String
    public let arguments: [HostText]
    public let isVerbatim: Bool

    public init(_ key: String, _ arguments: HostText...) {
        self.init(key: key, arguments: arguments)
    }

    public init(key: String, arguments: [HostText]) {
        self.key = key
        self.arguments = arguments
        isVerbatim = false
    }

    private init(verbatim text: String) {
        key = text
        arguments = []
        isVerbatim = true
    }

    public static func verbatim(_ text: String) -> HostText { HostText(verbatim: text) }

    public var english: String {
        guard !isVerbatim, !arguments.isEmpty else { return key }
        return String(format: key, arguments: arguments.map { $0.english as NSString as CVarArg })
    }

    public var catalogKeys: [String] {
        isVerbatim ? [] : [key] + arguments.flatMap(\.catalogKeys)
    }

    public static func englishSentences(_ sentences: [HostText]) -> String {
        sentences.map(\.english).joined(separator: " ")
    }
}
