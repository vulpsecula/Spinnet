import CoreGraphics
import CryptoKit
import Foundation
import ImageIO

/// The bounds of fetching a website's icon.
public enum WebsiteIconBudgets {
    public static let maximumPageBytes = 4 * 1_024 * 1_024
    public static let maximumImageBytes = 1_024 * 1_024
    public static let maximumImageEdge = 4_096
    /// The longest title kept, in characters.
    public static let maximumTitleLength = 60
    public static let maximumRedirects = 5
    /// The most pictures tried for one site.
    public static let maximumCandidates = 6
    public static let requestTimeout: TimeInterval = 10
    /// How long a kept icon is shown before it is asked for again.
    public static let refreshInterval: TimeInterval = 7 * 24 * 60 * 60
    /// How long a site without an answer is left alone.
    public static let retryInterval: TimeInterval = 60 * 60
}

/// The icons and titles of the websites configured Actions open, fetched from
/// the sites themselves. An icon is kept as a PNG tile, a title as text.
///
/// Only a site's front page and icon files are asked for, over HTTPS and
/// without cookies: never the configured address, which may carry a secret
/// or do something when it is opened. Hosts on the local network are left
/// alone, since reaching them would ask the user for access.
public final class WebsiteIcons {
    private let transport: HTTPSTransport
    private let directory: URL
    private let now: () -> Date
    private let runInBackground: (@escaping () -> Void) -> Void
    private let lock = NSLock()
    /// The kept file of each site, by the site's name in `directory`.
    private var kept: [String: URL] = [:]
    /// The title of each site whose front page answered, "" when it named none.
    private var titles: [String: String] = [:]
    private var wanted: Set<String> = []
    private var attempts: [String: Date] = [:]
    private var inFlight: Set<String> = []

    /// Called, on the thread that fetched it, when a site's icon or title changes.
    public var onChange: () -> Void = {}

    /// `directory` holds what is kept and may be emptied at any time.
    public init(transport: HTTPSTransport, directory: URL, now: @escaping () -> Date = Date.init,
                runInBackground: ((@escaping () -> Void) -> Void)? = nil) {
        self.transport = transport
        self.directory = directory
        self.now = now
        if let runInBackground {
            self.runInBackground = runInBackground
        } else {
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 2
            queue.qualityOfService = .utility
            self.runInBackground = { queue.addOperation($0) }
        }
        // A file is "<site>.<content>.png", so a changed icon is a new file
        // and nothing drawn from the old one is mistaken for it.
        // Its title is "<site>.txt".
        for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            let name = String(file.lastPathComponent.prefix { $0 != "." })
            switch file.pathExtension {
            case "png": kept[name] = file
            case "txt": titles[name] = try? String(contentsOf: file, encoding: .utf8)
            default: break
            }
        }
    }

    /// The kept icon of the site `url` is on. Reads no network.
    public func icon(for url: URL) -> URL? {
        guard let site = Self.frontPage(of: url) else { return nil }
        guard let file = lock.withLock({ kept[Self.name(of: site)] }),
              FileManager.default.fileExists(atPath: file.path) else { return nil }
        return file
    }

    /// What the site `url` is on calls itself; nil until its front page has
    /// answered, and for one that says nothing. Reads no network.
    public func title(for url: URL) -> String? {
        guard let site = Self.frontPage(of: url),
              let title = lock.withLock({ titles[Self.name(of: site)] }), !title.isEmpty else { return nil }
        return title
    }

    /// Fetches the icons and titles of the sites `urls` are on that are
    /// missing or due, and forgets those of every other site.
    public func prepare(for urls: [URL]) {
        let sites = Dictionary(urls.compactMap(Self.frontPage).map { (Self.name(of: $0), $0) }) { first, _ in first }
        let (forgotten, due) = lock.withLock { () -> ([URL], [(String, URL)]) in
            wanted = Set(sites.keys)
            let icons = kept.filter { !wanted.contains($0.key) }
            icons.keys.forEach { kept[$0] = nil }
            let unnamed = titles.keys.filter { !wanted.contains($0) }
            unnamed.forEach { titles[$0] = nil }
            let due = sites.filter { name, _ in
                guard !inFlight.contains(name) else { return false }
                if let attempt = attempts[name], now().timeIntervalSince(attempt) < WebsiteIconBudgets.retryInterval,
                   now() >= attempt { return false }
                guard titles[name] != nil, let file = kept[name],
                      let fetched = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
                else { return true }
                return now().timeIntervalSince(fetched) >= WebsiteIconBudgets.refreshInterval
            }
            for name in due.keys { inFlight.insert(name); attempts[name] = now() }
            return (icons.values + unnamed.map(titleFile), due.map { ($0.key, $0.value) })
        }
        forgotten.forEach { try? FileManager.default.removeItem(at: $0) }
        for (name, site) in due {
            runInBackground { [weak self] in
                guard let self else { return }
                let (tile, title) = self.lock.withLock { self.wanted.contains(name) } ? self.fetch(site) : (nil, nil)
                self.keep(tile, title, name)
            }
        }
    }

    /// Keeps what was found; what is nil stays as it was. A site that gave an
    /// icon but no page counts as untitled until its icon is due again.
    private func keep(_ tile: Data?, _ title: String?, _ name: String) {
        let changed = lock.withLock { () -> Bool in
            inFlight.remove(name)
            guard wanted.contains(name) else { return false }
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let title = title ?? (tile != nil && titles[name] == nil ? "" : nil)
            let hasNewTitle = title.map { keepTitle($0, name) } ?? false
            let hasNewIcon = tile.map { keepIcon($0, name) } ?? false
            return hasNewTitle || hasNewIcon
        }
        if changed { onChange() }
    }

    private func keepTitle(_ title: String, _ name: String) -> Bool {
        let old = titles.updateValue(title, forKey: name)
        guard old != title else { return false }
        try? Data(title.utf8).write(to: titleFile(name), options: .atomic)
        return old ?? "" != title
    }

    private func titleFile(_ name: String) -> URL { directory.appendingPathComponent("\(name).txt") }

    private func keepIcon(_ tile: Data, _ name: String) -> Bool {
        let files = FileManager.default
        let file = directory.appendingPathComponent("\(name).\(Self.digest(tile).prefix(16)).png")
        // Written again even when unchanged: its date is when it was fetched.
        guard (try? tile.write(to: file, options: .atomic)) != nil else { return false }
        try? files.setAttributes([.modificationDate: now()], ofItemAtPath: file.path)
        let old = kept.updateValue(file, forKey: name)
        guard old?.lastPathComponent != file.lastPathComponent else { return false }
        if let old { try? files.removeItem(at: old) }
        return true
    }

    // MARK: Sites

    /// The HTTPS front page of the site `url` is on, without its path, query
    /// or account; nil for a host on the local network.
    static func frontPage(of url: URL) -> URL? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true), isPublicHost(parts.host) else { return nil }
        var page = URLComponents()
        page.scheme = "https"
        page.host = parts.host?.lowercased()
        if let port = parts.port, !(port == 80 && parts.scheme == "http"), port != 443 { page.port = port }
        page.path = "/"
        return page.url
    }

    private static func isPublicHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased(), host.contains("."), !host.contains(":") else { return false }
        let last = host.split(separator: ".").last ?? ""
        return !last.isEmpty && !last.allSatisfy(\.isNumber)
            && !["local", "localhost", "internal", "lan", "home", "arpa", "test"].contains(String(last))
    }

    private static func name(of site: URL) -> String { String(digest(Data(site.absoluteString.utf8)).prefix(32)) }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Fetching

    /// The site's icon, and its title: nil when the front page did not
    /// answer, "" when it did without a usable one.
    private func fetch(_ site: URL) -> (tile: Data?, title: String?) {
        var page = site
        var title: String?
        var declared: [(url: URL, isTouch: Bool)] = []
        if let answer = get(site, accept: "text/html", limit: WebsiteIconBudgets.maximumPageBytes) {
            page = answer.url
            let html = String(decoding: answer.body, as: UTF8.self)
            declared = Self.icons(in: html, at: page)
            title = Self.title(in: html, at: page, of: site) ?? ""
        }
        let wellKnown = { (path: String) in URL(string: path, relativeTo: page)?.absoluteURL }
        // The icon a browser's tab shows is the one the user knows the site
        // by; a touch icon may be another drawing, so it only fills in.
        let half = WebsiteIconBudgets.maximumCandidates / 2 - 1
        var candidates = Array(declared.filter { !$0.isTouch }.map(\.url).prefix(half))
        candidates += [wellKnown("/favicon.ico")].compactMap { $0 }
        candidates += declared.filter(\.isTouch).map(\.url).prefix(half)
        candidates += [wellKnown("/apple-touch-icon.png")].compactMap { $0 }
        var tried: Set<URL> = []
        for candidate in candidates where tried.insert(candidate).inserted {
            if let answer = get(candidate, accept: "image/*", limit: WebsiteIconBudgets.maximumImageBytes),
               let tile = Self.tile(from: answer.body) { return (tile, title) }
        }
        return (nil, title)
    }

    private func get(_ url: URL, accept: String, limit: Int) -> (url: URL, body: Data)? {
        var url = url
        for _ in 0...WebsiteIconBudgets.maximumRedirects {
            guard url.scheme?.lowercased() == "https", Self.isPublicHost(url.host), url.user == nil,
                  let response = try? transport.send(HTTPSTransportRequest(
                    method: "GET", url: url, headers: ["Accept": accept], body: nil,
                    timeout: WebsiteIconBudgets.requestTimeout, maximumResponseBytes: limit)) else { return nil }
            if response.status == 200 { return (url, response.body) }
            guard [301, 302, 303, 307, 308].contains(response.status),
                  let location = response.headers.first(where: { $0.key.lowercased() == "location" })?.value,
                  let next = URL(string: location, relativeTo: url)?.absoluteURL else { return nil }
            url = next
        }
        return nil
    }

    // MARK: The page's icons

    private static let linkTag = try! NSRegularExpression(pattern: "<link\\b[^>]*>", options: .caseInsensitive)
    private static let attribute = try! NSRegularExpression(
        pattern: "([a-z-]+)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+))", options: .caseInsensitive)

    /// The icons `html` links to, the largest first: those for a browser's
    /// tab, and the touch icons made for a phone's Home Screen. One for a
    /// Dark browser is left out, since the tile under it is white.
    static func icons(in html: String, at page: URL) -> [(url: URL, isTouch: Bool)] {
        let text = html as NSString
        var found: [(url: URL, side: Int, isTouch: Bool)] = []
        for tag in linkTag.matches(in: html, range: NSRange(location: 0, length: text.length)) {
            let link = text.substring(with: tag.range)
            let values = attributes(of: link)
            let relations = (values["rel"] ?? "").lowercased().split(whereSeparator: \.isWhitespace)
            let isTouch = relations.contains { $0.hasPrefix("apple-touch-icon") }
            guard isTouch || relations.contains("icon"), values["type"]?.lowercased().contains("svg") != true,
                  values["media"]?.lowercased().contains("dark") != true,
                  let href = values["href"]?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "&amp;", with: "&"),
                  !href.isEmpty, let url = URL(string: href, relativeTo: page)?.absoluteURL,
                  url.pathExtension.lowercased() != "svg" else { continue }
            let side = (values["sizes"] ?? "").lowercased().split(whereSeparator: \.isWhitespace)
                .compactMap { $0.split(separator: "x").first.flatMap { Int($0) } }.max()
            found.append((url, side ?? (isTouch ? 180 : 32), isTouch))
        }
        return found.enumerated().sorted { first, second in
            let (a, b) = (first.element, second.element)
            return a.side == b.side ? first.offset < second.offset : a.side > b.side
        }.map { ($0.element.url, $0.element.isTouch) }
    }

    private static func attributes(of tag: String) -> [String: String] {
        let text = tag as NSString
        var values: [String: String] = [:]
        for match in attribute.matches(in: tag, range: NSRange(location: 0, length: text.length)) {
            guard let value = (2...4).map(match.range(at:)).first(where: { $0.location != NSNotFound }) else { continue }
            values[text.substring(with: match.range(at: 1)).lowercased()] = text.substring(with: value)
        }
        return values
    }

    // MARK: The page's title

    private static let metaTag = try! NSRegularExpression(
        pattern: "<meta\\b(?:[^>\"']|\"[^\"]*\"|'[^']*')*+>", options: .caseInsensitive)
    private static let titleTag = try! NSRegularExpression(
        pattern: "<title\\b[^>]*>(.*?)</title", options: [.caseInsensitive, .dotMatchesLineSeparators])
    private static let titleSeparator = try! NSRegularExpression(pattern:
        "\\s+[-–—·•:]\\s+|\\s*[|｜]\\s*|(?<=[\\p{Han})）])\\s*[-–—_]\\s*|\\s*[-–—_]\\s*(?=\\p{Han})")
    /// Parts of a page's title that name the page, not the site.
    private static let pageNames: Set<String> = [
        "home", "homepage", "home page", "index", "welcome", "official site", "official website", "首页", "主页", "官网", "官方网站",
        "验证码", "安全验证"
    ]

    /// What `html` calls `site`, whose front page led to `page`: the name it
    /// declares, else the part of its title that names the site. Nil without a
    /// usable one. A page of another site, often its sign-in, says nothing,
    /// and one of another subdomain only what it declares.
    static func title(in html: String, at page: URL, of site: URL) -> String? {
        guard let host = page.host.map(bare), let asked = site.host.map(bare),
              host == asked || host.hasSuffix("." + asked) || asked.hasSuffix("." + host) else { return nil }
        let text = html as NSString, whole = NSRange(location: 0, length: text.length)
        var declared: [String: String] = [:]
        for tag in metaTag.matches(in: html, range: whole) {
            let values = attributes(of: text.substring(with: tag.range))
            guard let key = (values["property"] ?? values["name"])?.lowercased(), declared[key] == nil,
                  let name = values["content"].flatMap({ siteName(in: $0, of: asked) }) else { continue }
            declared[key] = name
        }
        if let name = declared["og:site_name"] ?? declared["application-name"] { return name }
        guard host == asked, let tag = titleTag.firstMatch(in: html, range: whole) else { return nil }
        return siteName(in: text.substring(with: tag.range(at: 1)), of: asked)
    }

    private static func bare(_ host: String) -> String {
        let host = host.lowercased()
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The part of `html`'s text that names the site at `host`, without the
    /// page's own name or what the site says about itself.
    private static func siteName(in html: String, of host: String) -> String? {
        guard let text = plainText(html) else { return nil }
        var parts: [String] = [], start = 0
        let line = text as NSString
        for separator in titleSeparator.matches(in: text, range: NSRange(location: 0, length: line.length)) {
            parts.append(line.substring(with: NSRange(location: start, length: separator.range.location - start)))
            start = NSMaxRange(separator.range)
        }
        parts.append(line.substring(from: start))
        parts.removeAll { $0.isEmpty || pageNames.contains($0.lowercased()) }
        // "Breaking News - CNN" names cnn.com by its second part, and
        // "Figma: The canvas" and "BBC Home" by their beginnings.
        let domain = host.split(separator: ".").dropLast().max { $0.count < $1.count } ?? ""
        let names = { (part: String) in part.lowercased().filter { $0.isLetter || $0.isNumber }.contains(domain) }
        guard domain.count >= 3, var name = parts.first(where: names) else { return parts.first.map(shortened) }
        for ending in [": ", " Home"] {
            guard let end = name.range(of: ending), ending == ": " || end.upperBound == name.endIndex else { continue }
            let beginning = String(name[..<end.lowerBound])
            if names(beginning) { name = beginning }
        }
        return shortened(name)
    }

    private static func shortened(_ name: String) -> String {
        guard name.count > WebsiteIconBudgets.maximumTitleLength else { return name }
        return name.prefix(WebsiteIconBudgets.maximumTitleLength - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    private static let entity = try! NSRegularExpression(pattern: "&(?:#(\\d{1,7})|#[xX]([0-9a-fA-F]{1,6})|([a-zA-Z]+));")
    private static let namedEntities = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "middot": "·", "bull": "•", "ndash": "–",
        "mdash": "—", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "hellip": "…", "laquo": "«", "raquo": "»",
        "copy": "©", "reg": "®", "trade": "™"
    ]

    /// `html`'s text on one line, without the characters that would hide or
    /// reorder others; nil when empty or in another encoding than UTF-8.
    private static func plainText(_ html: String) -> String? {
        var text = "", end = 0
        let source = html as NSString
        for match in entity.matches(in: html, range: NSRange(location: 0, length: source.length)) {
            let group = { (index: Int) -> String? in
                match.range(at: index).location == NSNotFound ? nil : source.substring(with: match.range(at: index))
            }
            let code = group(1).flatMap { UInt32($0) } ?? group(2).flatMap { UInt32($0, radix: 16) }
            let value = code.flatMap(Unicode.Scalar.init).map(String.init) ?? group(3).flatMap { namedEntities[$0.lowercased()] }
            text += source.substring(with: NSRange(location: end, length: match.range.location - end))
            text += value ?? source.substring(with: match.range)
            end = NSMaxRange(match.range)
        }
        text += source.substring(from: end)
        guard !text.contains("\u{FFFD}") else { return nil }
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let shown = String(String.UnicodeScalarView(line.unicodeScalars.filter {
            ![.control, .format, .privateUse].contains($0.properties.generalCategory)
        })).trimmingCharacters(in: .whitespaces)
        return shown.isEmpty ? nil : shown
    }

    // MARK: The tile

    private static let tileSide = 256

    /// `data`'s picture as a rounded tile the size of an App icon's body. A
    /// picture that fills its square is cut to the tile's shape. A small or
    /// transparent one lies on a white tile, so a dark mark stays visible in
    /// a Dark Menu and a few pixels are not blown up.
    static func tile(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        // An .ico holds several sizes.
        let sizes = (0..<min(CGImageSourceGetCount(source), 32)).compactMap { index -> (index: Int, side: Int)? in
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  min(width, height) >= 16, max(width, height) <= WebsiteIconBudgets.maximumImageEdge else { return nil }
            return (index, max(width, height))
        }
        guard let best = sizes.max(by: { $0.side < $1.side }),
              let image = CGImageSourceCreateThumbnailAtIndex(source, best.index, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: tileSide
              ] as CFDictionary),
              let plain = bitmap({ $0.draw(image, in: fitted(image, side: CGFloat(tileSide))) }) else { return nil }

        let bounds = CGRect(x: 0, y: 0, width: tileSide, height: tileSide)
        let radius = CGFloat(tileSide) * 0.225
        let shape = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let covered = coverage(of: plain)
        guard covered > 0, let tile = bitmap({ context in
            context.addPath(shape)
            context.clip()
            if best.side >= 64, covered >= 0.9 {
                context.draw(image, in: fitted(image, side: CGFloat(tileSide)))
            } else {
                context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
                context.fill(bounds)
                context.draw(image, in: fitted(image, side: CGFloat(tileSide) * (best.side >= 64 ? 0.72 : 0.56)))
                context.addPath(shape)
                context.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.12))
                context.setLineWidth(4)
                context.strokePath()
            }
        })?.makeImage() else { return nil }
        let encoded = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(encoded, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, tile, nil)
        return CGImageDestinationFinalize(destination) ? encoded as Data : nil
    }

    private static func fitted(_ image: CGImage, side: CGFloat) -> CGRect {
        let scale = side / CGFloat(max(image.width, image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        return CGRect(x: (CGFloat(tileSide) - size.width) / 2, y: (CGFloat(tileSide) - size.height) / 2,
                      width: size.width, height: size.height)
    }

    private static func bitmap(_ draw: (CGContext) -> Void) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: tileSide, height: tileSide, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        draw(context)
        return context
    }

    /// The share of the square `context` drew solidly.
    private static func coverage(of context: CGContext) -> Double {
        guard let data = context.data else { return 0 }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var solid = 0
        for row in 0..<context.height {
            for column in 0..<context.width where bytes[row * context.bytesPerRow + column * 4 + 3] >= 128 { solid += 1 }
        }
        return Double(solid) / Double(context.width * context.height)
    }
}
