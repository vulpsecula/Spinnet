import Foundation

public struct AppBundleIdentifier: RawRepresentable, Codable, Hashable, Comparable {
    public let rawValue: String

    public init?(validating rawValue: String?) {
        guard let rawValue,
              !rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        self.rawValue = rawValue
    }

    public init?(rawValue: String) { self.init(validating: rawValue) }

    public static func isPlausible(_ value: String) -> Bool {
        guard value.utf8.count <= 255 else { return false }
        let parts = value.utf8.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        return parts.count > 1 && parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { byte in
                (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
                    || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                    || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                    || byte == UInt8(ascii: "-")
            }
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let identifier = Self(validating: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "An App has no bundle identifier")
        }
        self = identifier
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

public enum AppSlotOverride: Codable, Equatable, Hashable {
    case item(MenuItemConfiguration)
    case empty

    public var item: MenuItemConfiguration? {
        guard case .item(let item) = self else { return nil }
        return item
    }

    public init(item: MenuItemConfiguration?) {
        self = item.map(Self.item) ?? .empty
    }

    private enum CodingKeys: String, CodingKey {
        case item
    }

    private struct AnyKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    /// A saved override is exactly `{"item": ...}`, null for an empty Slot.
    /// Any other shape is refused rather than read as an empty Slot.
    public init(from decoder: Decoder) throws {
        let keys = try decoder.container(keyedBy: AnyKey.self).allKeys.map(\.stringValue)
        guard keys == [CodingKeys.item.stringValue] else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "An App Override must hold exactly one Menu Item or null"
            ))
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(item: try container.decode(MenuItemConfiguration?.self, forKey: .item))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(item, forKey: .item)
    }
}

public struct AppMenuSlot: Codable, Equatable {
    public let defaultIndex: Int?
    public internal(set) var replacement: AppSlotOverride?

    static func added(_ item: MenuItemConfiguration?) -> Self {
        Self(defaultIndex: nil, replacement: AppSlotOverride(item: item))
    }

    func item(in defaults: [MenuSlotConfiguration]) -> MenuItemConfiguration? {
        if let replacement { return replacement.item }
        return defaultIndex.flatMap { defaults[$0].item }
    }

    private enum CodingKeys: String, CodingKey {
        case defaultIndex = "default_slot_index"
        case replacement
    }
}
