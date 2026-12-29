import Foundation

enum PluginPackageArchive {
    static let maximumEntries = 2_048
    static let maximumUnpackedBytes = 64 * 1024 * 1024

    struct Refusal: Error, LocalizedError, Equatable {
        let reason: String
        var errorDescription: String? { reason }
    }

    static func unpack(_ archive: Data, into directory: URL) throws -> URL {
        let paths: [[String]]
        do {
            // Finder's resource-fork sidecars are not part of the package.
            paths = try ZipArchive.unpack(archive, into: directory,
                                          limits: .init(entries: maximumEntries, unpackedBytes: maximumUnpackedBytes),
                                          skips: { $0.first == "__MACOSX" })
        } catch let refusal as ZipArchive.Refusal {
            throw Refusal(reason: reason(for: refusal))
        }
        let topLevel = Set(paths.map { $0[0] })
        guard topLevel.count == 1, let name = topLevel.first, name.hasSuffix(".spinnetplugin"),
              paths.contains(where: { $0.count > 1 }) else {
            throw Refusal(reason: "The package archive must hold exactly one .spinnetplugin folder at its top level")
        }
        return directory.appendingPathComponent(name)
    }

    private static func reason(for refusal: ZipArchive.Refusal) -> String {
        switch refusal {
        case .malformed: return "The package archive is not a readable ZIP file"
        case .zip64: return "ZIP64 package archives are not supported"
        case .tooManyEntries: return "The package archive holds more than \(maximumEntries) entries"
        case .tooLarge: return "The package archive unpacks to more than \(maximumUnpackedBytes / 1024 / 1024) MiB"
        case .duplicate(let name): return "The package archive lists \(name) twice"
        case .encrypted: return "Encrypted package archives are not supported"
        case .compressionMethod(let name): return "The package archive uses an unsupported compression method for \(name)"
        case .link(let name): return "The package archive contains a link or special file: \(name)"
        case .unsafePath(let name): return "The package archive contains an unsafe path: \(name)"
        case .damaged(let name, .checksum): return "The package archive is damaged: \(name) fails its checksum"
        case .damaged(let name, .noData): return "The package archive is damaged: \(name) has no data"
        case .damaged(let name, .size): return "The package archive is damaged: \(name) does not unpack to its recorded size"
        }
    }
}
