import Foundation
import os

/// Every Lucide icon a user can give a Menu Item, read from
/// LucideIcons.deflate, which script/build_lucide_library.py writes. The whole
/// set is unpacked for the icon panel and to look up an icon the first time
/// only; what stays in memory is the icons that Menu Items use.
enum LucideLibrary {
    struct Entry {
        let icon: LucideIcon
        let group: String
        let words: String
    }

    private static let found = OSAllocatedUnfairLock<[String: LucideIcon?]>(initialState: [:])

    static func icon(named name: String) -> LucideIcon? {
        if let known = found.withLock({ $0[name] }) { return known }
        prepare([name])
        return found.withLock { $0[name] } ?? nil
    }

    /// Unpacks the set once for all of `names`, so that a Menu about to open
    /// finds its icons ready.
    static func prepare(_ names: Set<String>) {
        let missing = names.filter { name in found.withLock { $0[name] == nil } }
        guard !missing.isEmpty else { return }
        let data = unpacked() ?? Data()
        for name in missing {
            let icon = data.range(of: Data("\n\(name)\t".utf8)).flatMap { start -> LucideIcon? in
                let line = data[(start.lowerBound + 1)...].prefix { $0 != UInt8(ascii: "\n") }
                return entry(String(decoding: line, as: UTF8.self)[...])?.icon
            }
            found.withLock { $0[name] = .some(icon) }
        }
    }

    static func entries() -> [Entry] {
        guard let data = unpacked() else { return [] }
        return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap(entry)
    }

    /// Reads only these icons of the set, in the order of `names`.
    static func entries(named names: [String]) -> [Entry] {
        guard let data = unpacked() else { return [] }
        let wanted = Set(names.map { Data($0.utf8) })
        var found: [String: Entry] = [:]
        for line in data.split(separator: UInt8(ascii: "\n")) {
            guard wanted.contains(Data(line.prefix { $0 != UInt8(ascii: "\t") })),
                  let entry = entry(String(decoding: line, as: UTF8.self)[...]) else { continue }
            found[entry.icon.name] = entry
        }
        return names.compactMap { found[$0] }
    }

    private static func entry(_ line: Substring) -> Entry? {
        let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
        guard fields.count == 4 else { return nil }
        return Entry(icon: LucideIcon(name: String(fields[0]), paths: fields[3].split(separator: "|").map(String.init)),
                     group: String(fields[1]), words: String(fields[2]))
    }

    private static func unpacked() -> Data? {
        let url = Bundle.main.url(forResource: "LucideIcons", withExtension: "deflate") // Not localized: a resource name
            ?? Bundle.module.url(forResource: "LucideIcons", withExtension: "deflate") // Not localized: a resource name
        return url.flatMap { try? NSData(contentsOf: $0).decompressed(using: .zlib) as Data }
    }
}
