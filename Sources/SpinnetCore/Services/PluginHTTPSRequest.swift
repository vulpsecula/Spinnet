import Foundation

enum HTTPSDestination {
    static func host(of url: URL) -> String? {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return nil }
        return host
    }
}

public enum HTTPSRequestBudgets {
    /// Wall-clock budget for the whole request, redirects included. It sits
    /// inside the four-second scripted Action deadline so the script still has
    /// time to use the response.
    public static let timeout: TimeInterval = 3

    public static let maximumRequestBodyBytes = 128 * 1024

    /// Largest response body returned to a Plugin, in bytes. Even if every
    /// byte needs a six-byte JSON escape, the response still fits one 1 MiB
    /// helper message.
    public static let maximumResponseBodyBytes = 128 * 1024

    public static let maximumRedirects = 3

    public static let maximumHeaders = 32

    public static let maximumCredentialUses = 4

    public static let maximumCredentialTemplateLength = 1024

    public static let maximumHMACChainSteps = 8

    public static let methods: Set<String> = ["GET", "POST"]

    public static let returnedResponseHeaders = ["content-type", "content-language", "retry-after"]
}

public struct HTTPSTransportRequest: Equatable {
    public let method: String
    public let url: URL
    public let headers: [String: String]
    public let body: Data?
    public let timeout: TimeInterval
    public let maximumResponseBytes: Int

    public init(method: String, url: URL, headers: [String: String], body: Data?,
                timeout: TimeInterval, maximumResponseBytes: Int) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.timeout = timeout
        self.maximumResponseBytes = maximumResponseBytes
    }
}

public struct HTTPSTransportResponse: Equatable {
    public let status: Int
    public let headers: [String: String]
    public let body: Data

    public init(status: Int, headers: [String: String], body: Data) {
        self.status = status
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }) { first, _ in first }
        self.body = body
    }
}

public enum HTTPSTransportError: Error, Equatable {
    case connectionFailed
    case timedOut
    case responseTooLarge
    case cancelled
}

/// The seam between the Host's HTTPS policy and the network. A transport
/// sends exactly one request: it must not follow redirects (the Host decides
/// where a redirect may go), and must not share cookies, a cache, or stored
/// credentials between requests. Tests use a deterministic transport.
public protocol HTTPSTransport {
    func send(_ request: HTTPSTransportRequest) throws -> HTTPSTransportResponse
    func send(_ request: HTTPSTransportRequest,
              cancellation: HostFetchedSections.Cancellation) throws -> HTTPSTransportResponse
}

public extension HTTPSTransport {
    func send(_ request: HTTPSTransportRequest,
              cancellation: HostFetchedSections.Cancellation) throws -> HTTPSTransportResponse {
        guard !cancellation.isCancelled else { throw HTTPSTransportError.cancelled }
        return try send(request)
    }
}

struct PluginHTTPSRequestPerformer {
    let transport: HTTPSTransport
    let consentedHosts: [String]
    let credential: (String) throws -> String?
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var timeout: TimeInterval = HTTPSRequestBudgets.timeout
    var cancellation = HostFetchedSections.Cancellation()

    private struct Prepared {
        let request: CredentialUse.Request
        let credentialUses: [CredentialUse]
    }

    func perform(_ input: JSONValue) throws -> JSONValue {
        try send(prepare(input))
    }

    func validate(_ input: JSONValue) throws {
        _ = try prepare(input)
    }

    private func prepare(_ input: JSONValue) throws -> Prepared {
        guard case .object(let fields) = input,
              Set(fields.keys).isSubset(of: ["method", "url", "headers", "body", "credential_uses"]) else {
            throw PluginHostServiceError.invalidInput(
                "https_request expects method, url, and optional headers, body, and credential_uses"
            )
        }
        guard case .string(let method) = fields["method"], HTTPSRequestBudgets.methods.contains(method) else {
            throw PluginHostServiceError.invalidInput("https_request method must be GET or POST")
        }
        guard case .string(let urlText) = fields["url"], let url = URL(string: urlText) else {
            throw PluginHostServiceError.invalidInput("https_request expects an absolute https URL")
        }
        try requireConsented(url, isRedirect: false)
        let headers = try parseHeaders(fields["headers"])
        var body: Data?
        switch fields["body"] {
        case nil, .null?:
            body = nil
        case .string(let text)?:
            guard method == "POST" else {
                throw PluginHostServiceError.invalidInput("A GET request has no body")
            }
            guard text.utf8.count <= HTTPSRequestBudgets.maximumRequestBodyBytes else {
                throw PluginHostServiceError.invalidInput("The request body exceeds \(HTTPSRequestBudgets.maximumRequestBodyBytes) bytes")
            }
            body = Data(text.utf8)
        default:
            throw PluginHostServiceError.invalidInput("The request body must be a string")
        }
        let request = CredentialUse.Request(method: method, url: url, headers: headers, body: body)
        let uses = try parseCredentialUses(fields["credential_uses"], for: request)
        return Prepared(request: request, credentialUses: uses)
    }

    private func send(_ prepared: Prepared) throws -> JSONValue {
        // The request as the Plugin wrote it, and as it leaves with its
        // Credential Uses applied. Only the original host ever sees the second.
        let plain = prepared.request
        var credentialed = plain
        for use in prepared.credentialUses {
            guard let secret = try credential(use.reference), !secret.isEmpty else {
                throw PluginHostServiceError.failed(
                    "No credential is stored for reference \(use.reference); enter it in the Configuration Sheet"
                )
            }
            try use.apply(use.value(with: secret), to: &credentialed)
        }

        let originalHost = plain.url.host?.lowercased()
        let response = try sendFollowingRedirects(
            credentialed.url, method: plain.method, maximumResponseBytes: HTTPSRequestBudgets.maximumResponseBodyBytes,
            wording: .request
        ) { url, keepsBody in
            // A redirect to another host gets the request without any
            // credential: no placed header, and the body as the Plugin wrote it.
            let isOriginalHost = url.host?.lowercased() == originalHost
            let body = keepsBody ? (isOriginalHost ? credentialed.body : plain.body) : nil
            return (isOriginalHost ? credentialed.headers : plain.headers, body)
        }
        return try result(for: response)
    }

    func fetchImage(_ url: URL, maximumBytes: Int) throws -> Data {
        try requireConsented(url, isRedirect: false)
        let response = try sendFollowingRedirects(url, method: "GET", maximumResponseBytes: maximumBytes,
                                                  wording: .image(maximumBytes: maximumBytes)) { _, _ in
            (["Accept": "image/png, image/jpeg"], nil)
        }
        guard (200..<300).contains(response.status) else {
            throw PluginHostServiceError.failed("The image's server answered \(response.status)")
        }
        guard response.body.count <= maximumBytes else { throw Wording.image(maximumBytes: maximumBytes).tooLarge }
        return response.body
    }

    private struct Wording {
        let cancelled: PluginHostServiceError
        let timedOut: PluginHostServiceError
        let tooLarge: PluginHostServiceError
        let failed: (_ host: String) -> PluginHostServiceError

        static let request = Wording(
            cancelled: .failed("The request was cancelled"), timedOut: .failed("The request timed out"),
            tooLarge: PluginHTTPSRequestPerformer.responseTooLarge,
            // Transport errors can quote the request; none of it is passed on.
            failed: { .failed("The request to \($0) failed") }
        )

        static func image(maximumBytes: Int) -> Wording {
            Wording(cancelled: .failed("The image was cancelled"), timedOut: .failed("The image timed out"),
                    tooLarge: .failed("The image exceeds \(maximumBytes) bytes"),
                    failed: { .failed("The image from \($0) could not be loaded") })
        }
    }

    private func sendFollowingRedirects(
        _ url: URL, method: String, maximumResponseBytes: Int, wording: Wording,
        hop: (_ url: URL, _ keepsBody: Bool) -> (headers: [String: String], body: Data?)
    ) throws -> HTTPSTransportResponse {
        let deadline = now() + timeout
        var current = url
        var currentMethod = method
        var keepsBody = true
        var redirects = 0
        while true {
            guard !cancellation.isCancelled else { throw wording.cancelled }
            let remaining = deadline - now()
            guard remaining > 0 else { throw wording.timedOut }
            let (headers, body) = hop(current, keepsBody)
            let response: HTTPSTransportResponse
            do {
                response = try transport.send(HTTPSTransportRequest(
                    method: currentMethod, url: current, headers: headers, body: body,
                    timeout: remaining, maximumResponseBytes: maximumResponseBytes
                ), cancellation: cancellation)
            } catch HTTPSTransportError.timedOut {
                throw wording.timedOut
            } catch HTTPSTransportError.responseTooLarge {
                throw wording.tooLarge
            } catch HTTPSTransportError.cancelled {
                throw wording.cancelled
            } catch {
                throw wording.failed(current.host ?? "the host")
            }
            guard [301, 302, 303, 307, 308].contains(response.status), let location = response.headers["location"] else {
                return response
            }
            redirects += 1
            guard redirects <= HTTPSRequestBudgets.maximumRedirects else {
                throw PluginHostServiceError.failed("Too many redirects")
            }
            guard let next = URL(string: location, relativeTo: current)?.absoluteURL else {
                throw PluginHostServiceError.failed("The server sent an invalid redirect")
            }
            try requireConsented(next, isRedirect: true)
            if response.status == 303 || (currentMethod == "POST" && [301, 302].contains(response.status)) {
                currentMethod = "GET"
                keepsBody = false
            }
            current = next
        }
    }

    fileprivate static let responseTooLarge = PluginHostServiceError.failed(
        "The response exceeds \(HTTPSRequestBudgets.maximumResponseBodyBytes) bytes"
    )

    private func result(for response: HTTPSTransportResponse) throws -> JSONValue {
        guard response.body.count <= HTTPSRequestBudgets.maximumResponseBodyBytes else {
            throw Self.responseTooLarge
        }
        guard let text = String(data: response.body, encoding: .utf8) else {
            throw PluginHostServiceError.failed("The response is not UTF-8 text")
        }
        var headers: [String: JSONValue] = [:]
        for name in HTTPSRequestBudgets.returnedResponseHeaders {
            if let value = response.headers[name] { headers[name] = .string(value) }
        }
        return .object([
            "status": .number(Double(response.status)),
            "headers": .object(headers),
            "body": .string(text)
        ])
    }

    private func requireConsented(_ url: URL, isRedirect: Bool) throws {
        guard let host = HTTPSDestination.host(of: url) else {
            if isRedirect { throw PluginHostServiceError.failed("The server redirected away from https") }
            throw PluginHostServiceError.invalidInput("https_request expects an absolute https URL without credentials or a port")
        }
        guard consentedHosts.contains(host) else {
            if isRedirect { throw PluginHostServiceError.failed("The server redirected to \(host), which is outside the consented hosts") }
            throw PluginHostServiceError.capabilityScopeDenied(.contactHTTPS)
        }
    }

    private func parseHeaders(_ value: JSONValue?) throws -> [String: String] {
        guard let value, value != .null else { return [:] }
        guard case .object(let fields) = value, fields.count <= HTTPSRequestBudgets.maximumHeaders else {
            throw PluginHostServiceError.invalidInput("Headers must be an object of at most \(HTTPSRequestBudgets.maximumHeaders) strings")
        }
        var headers: [String: String] = [:]
        var seen = Set<String>()
        for (name, value) in fields {
            let lowered = name.lowercased()
            guard HTTPSHeaderRules.isToken(name), seen.insert(lowered).inserted, !HTTPSHeaderRules.isReserved(lowered),
                  case .string(let text) = value, HTTPSHeaderRules.isSafeValue(text) else {
                throw PluginHostServiceError.invalidInput("Header \(name) is not allowed; credentials are added by the Host")
            }
            headers[name] = text
        }
        return headers
    }

    private func parseCredentialUses(_ value: JSONValue?,
                                     for request: CredentialUse.Request) throws -> [CredentialUse] {
        var uses: [CredentialUse] = []
        if let value, value != .null {
            guard case .array(let declared) = value else {
                throw PluginHostServiceError.invalidInput("credential_uses must be an array of Credential Uses")
            }
            uses += try declared.map { try CredentialUse($0) }
        }
        guard uses.count <= HTTPSRequestBudgets.maximumCredentialUses else {
            throw PluginHostServiceError.invalidInput(
                "A request names at most \(HTTPSRequestBudgets.maximumCredentialUses) Credential Uses"
            )
        }
        // Each use is placed, with no value yet, on top of the ones before
        // it, so two cannot claim the same header, parameter, or field.
        var placed = request
        for use in uses {
            try use.apply("", to: &placed)
        }
        return uses
    }
}
