import Foundation

public enum MenuItemOwnIcon: Equatable, Hashable, Sendable {
    case symbol(String)
    /// A file in the Host's folder of chosen pictures, named by its contents.
    case picture(String)
    case lucide(String)

    public var symbolName: String? {
        if case .symbol(let name) = self { return name }
        return nil
    }

    public var pictureName: String? {
        if case .picture(let name) = self { return name }
        return nil
    }

    public var lucideName: String? {
        if case .lucide(let name) = self { return name }
        return nil
    }

    /// The icon as it may be saved, else nil: a saved icon that names neither
    /// a symbol, a picture nor a Lucide icon is dropped rather than failing the load.
    var normalized: Self? {
        switch self {
        case .symbol(let name):
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return PluginPageSymbol.isValid(name) ? .symbol(name) : nil
        case .picture(let name):
            return Self.isPictureName(name) ? self : nil
        case .lucide(let name):
            return Self.isLucideName(name) ? self : nil
        }
    }

    public static func isLucideName(_ name: String) -> Bool {
        (1...64).contains(name.utf8.count) && name.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || $0 == 45
        }
    }

    /// Refuses anything but a digest, so a saved name cannot lead out of the folder.
    public static func isPictureName(_ name: String) -> Bool {
        guard name.hasSuffix(".png") else { return false }
        let digest = name.dropLast(4).utf8
        return digest.count == 64 && digest.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

/// The colour the user gave a single-colour Menu Item Icon.
public enum MenuItemIconColor: String, CaseIterable, Hashable, Sendable {
    case gray, red, orange, ochre, green, teal, blue, purple, pink
}
