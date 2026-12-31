import Foundation
import SpinnetCore

/// Accepts only already-authorized representations, never the Store or payloads.
struct ClipboardHistoryCopyPresentation {
    let copy: ClipboardHistoryCopy
    var primary: ClipboardHistoryEntry? {
        let preference: [ClipboardContent.ContentType] = [.image, .fileReference, .richText, .text, .url, .binary]
        func rank(_ entry: ClipboardHistoryEntry) -> (Int, Int) {
            let type = preference.firstIndex(of: entry.contentType) ?? 6
            let format: Int
            switch entry.format {
            case "public.rtf": format = 0
            case ClipboardMarkdown.format, "public.markdown": format = 1
            case "public.html": format = 2
            default: format = 3
            }
            return (type, format)
        }
        return copy.representations.min { rank($0) < rank($1) }
    }
    var files: [ClipboardHistoryEntry] {
        copy.representations.filter { $0.contentType == .fileReference }
            .sorted { ($0.itemIndex ?? 0) < ($1.itemIndex ?? 0) }
    }
    var fileCount: Int { files.count }
    var fileTitle: String { localized("\(fileCount) files") }
    var fileOverview: String { files.map(\.text).joined(separator: "\n") }
    var fileIcon: String? { fileCount > 1 ? "doc.on.doc" : primary?.fileReference?.previewIcon }

    func text(for entry: ClipboardHistoryEntry) -> String {
        if entry.contentType == .richText,
           ![ClipboardMarkdown.format, "public.markdown"].contains(entry.format ?? ""),
           let item = entry.itemIndex,
           let plain = copy.representations.first(where: { $0.itemIndex == item && $0.contentType == .text }) {
            return plain.text
        }
        return ClipboardHistoryTextPresentation(entry: entry).text
    }

    func title(for entry: ClipboardHistoryEntry) -> String {
        guard entry.contentType == .image, ClipboardHistoryImageName.isNumbered(entry.text),
              let link = copy.representations.first(where: { $0.contentType == .url && $0.itemIndex == entry.itemIndex }),
              let name = ClipboardHistoryImageName.fileName(in: link.text) else { return text(for: entry) }
        return name
    }
}

enum ClipboardHistoryImageName {
    static func isNumbered(_ name: String) -> Bool { localizedNumber(name) != nil }

    static func localizedNumber(_ name: String) -> String? {
        if name == ClipboardContent.unnamedImageText { return localized("Image") }
        let prefix = ClipboardContent.unnamedImageText + " "
        guard name.hasPrefix(prefix) else { return nil }
        let number = String(name.dropFirst(prefix.count))
        return !number.isEmpty && number.allSatisfy(\.isNumber) ? localized("Image \(number)") : nil
    }

    static func fileName(in link: String) -> String? {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https", "file"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        let name = url.lastPathComponent
        return name.isEmpty || name == "/" ? nil : name
    }

    static func name(inHTML html: String) -> String? {
        guard let tag = html.range(of: #"<img\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]).map({ String(html[$0]) })
        else { return nil }
        func attribute(_ name: String) -> String? {
            guard let match = tag.range(of: #"\b\#(name)\s*=\s*("[^"]*"|'[^']*')"#, options: [.regularExpression, .caseInsensitive])
            else { return nil }
            let quoted = tag[match].drop { $0 != "\"" && $0 != "'" }
            let value = String(quoted.dropFirst().dropLast())
                .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        return attribute("alt") ?? attribute("src").flatMap(fileName(in:))
    }
}

struct ClipboardHistoryTextPresentation {
    let entry: ClipboardHistoryEntry
    var text: String {
        // Old source fields contain RTF control words, not display text.
        if entry.contentType == .richText, entry.format == "public.rtf", entry.text.hasPrefix("{\\rtf") {
            return OfflineClipboardPreview.text(Data(entry.text.utf8), format: "public.rtf") ?? localized("Rich text")
        }
        if entry.contentType == .image, let name = ClipboardHistoryImageName.localizedNumber(entry.text) { return name }
        return entry.text
    }
    var typeLabel: String {
        switch entry.contentType {
        case .text: return localized("Text")
        case .richText: return localized("Rich text")
        case .image: return localized("Image")
        case .fileReference: return localized("File")
        case .url: return localized("URL")
        case .binary: return localized("Binary")
        }
    }
}

struct ClipboardHistoryBrowsing: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case all, text, richText, links, images, files, other
        var id: Self { self }
        var title: String {
            switch self {
            case .all: return localized("All Types")
            case .text: return localized("Text")
            case .richText: return localized("Rich Text")
            case .links: return localized("Links")
            case .images: return localized("Images")
            case .files: return localized("Files")
            case .other: return localized("Other")
            }
        }
        init(_ type: ClipboardContent.ContentType) {
            switch type {
            case .text: self = .text
            case .richText: self = .richText
            case .url: self = .links
            case .image: self = .images
            case .fileReference: self = .files
            case .binary: self = .other
            }
        }
    }

    enum Sort: String, CaseIterable, Identifiable {
        case newest, oldest, application, type
        var id: Self { self }
        var title: String {
            switch self {
            case .newest: return localized("Newest First")
            case .oldest: return localized("Oldest First")
            case .application: return localized("Source Application")
            case .type: return localized("Type")
            }
        }
    }

    var text = ""
    var kind = Kind.all
    var application: String?
    var sort = Sort.newest

    var isFiltering: Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty || kind != .all || application != nil
    }
    var needsEveryPage: Bool { isFiltering || sort != .newest }

    static func kind(of copy: ClipboardHistoryCopy) -> Kind {
        ClipboardHistoryCopyPresentation(copy: copy).primary.map { Kind($0.contentType) } ?? .other
    }
    static func application(of copy: ClipboardHistoryCopy) -> String {
        ClipboardHistoryCopyPresentation(copy: copy).primary?.sourceApplicationName ?? ""
    }
    static func applications(in copies: [ClipboardHistoryCopy]) -> [String] {
        Set(copies.map(application(of:))).filter { !$0.isEmpty }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    static func applicationBundleIDs(in copies: [ClipboardHistoryCopy]) -> [String: String] {
        var ids: [String: String] = [:]
        for copy in copies {
            guard let entry = ClipboardHistoryCopyPresentation(copy: copy).primary,
                  !entry.sourceApplicationName.isEmpty, !entry.sourceBundleIdentifier.isEmpty else { continue }
            ids[entry.sourceApplicationName] = ids[entry.sourceApplicationName] ?? entry.sourceBundleIdentifier
        }
        return ids
    }

    private func matches(_ copy: ClipboardHistoryCopy, query: String) -> Bool {
        if kind != .all, Self.kind(of: copy) != kind { return false }
        if let application, Self.application(of: copy) != application { return false }
        guard !query.isEmpty else { return true }
        let presentation = ClipboardHistoryCopyPresentation(copy: copy)
        return copy.representations.contains {
            presentation.text(for: $0).localizedCaseInsensitiveContains(query)
                || $0.sourceApplicationName.localizedCaseInsensitiveContains(query)
        }
    }

    func apply(to copies: [ClipboardHistoryCopy]) -> [ClipboardHistoryCopy] {
        let query = text.trimmingCharacters(in: .whitespaces)
        let shown = query.isEmpty && kind == .all && application == nil
            ? copies : copies.filter { matches($0, query: query) }
        // Window pages already put pins first. Other sorts work within each group.
        if sort != .newest, shown.first?.isPinned == true, let split = shown.firstIndex(where: { !$0.isPinned }) {
            return sorted(Array(shown[..<split])) + sorted(Array(shown[split...]))
        }
        return sorted(shown)
    }

    private func sorted(_ shown: [ClipboardHistoryCopy]) -> [ClipboardHistoryCopy] {
        switch sort {
        case .newest: return Array(shown)
        case .oldest: return shown.reversed()
        case .application:
            return shown.map { (copy: $0, name: Self.application(of: $0)) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                .map(\.copy)
        case .type:
            let groups = Dictionary(grouping: shown, by: Self.kind(of:))
            return Kind.allCases.flatMap { groups[$0] ?? [] }
        }
    }
}

enum ClipboardHistoryAge {
    static func label(for date: Date, now: Date = Date()) -> String {
        let age = now.timeIntervalSince(date)
        if age < 60 { return localized("Just now") }
        if age >= 7 * 86_400 { return date.formatted(date: .abbreviated, time: .shortened) }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = HostLocalization.locale
        formatter.unitsStyle = .short
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
