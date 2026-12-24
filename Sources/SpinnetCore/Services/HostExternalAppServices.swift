import Foundation

public struct HostExternalAppServices {
    private let deepLinkOpener: (DeepLink) throws -> Void
    public let appScripts: AppScriptServices

    public init(deepLinkOpener: @escaping (DeepLink) throws -> Void = { _ in throw PluginHostServiceError.unavailable("Deep links") },
                appScripts: AppScriptServices = .init()) {
        self.deepLinkOpener = deepLinkOpener
        self.appScripts = appScripts
    }

    func openDeepLink(_ input: JSONValue, scope: PluginCapabilityScope?) throws {
        try deepLinkOpener(deepLink(from: input, scope: scope))
    }

    func deepLink(from input: JSONValue, scope: PluginCapabilityScope?) throws -> DeepLink {
        guard case .object(let fields) = input, case .string(let template)? = fields["template"],
              Set(fields.keys).isSubset(of: ["template", "parameters"]) else {
            throw PluginHostServiceError.invalidInput("open_deep_link expects a template and optional parameters")
        }
        var parameters: [String: JSONValue] = [:]
        if let supplied = fields["parameters"] {
            guard case .object(let values) = supplied else {
                throw PluginHostServiceError.invalidInput("open_deep_link parameters must be an object")
            }
            parameters = values
        }
        guard let scope else { throw PluginHostServiceError.capabilityScopeDenied(.controlExternalApp) }
        return try scope.deepLink(template: template, parameters: parameters)
    }

}
