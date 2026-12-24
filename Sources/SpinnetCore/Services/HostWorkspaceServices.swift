import Foundation

/// Validated resource opening and Plugin-scoped frontmost App identification.
public struct HostWorkspaceServices {
    private let targetedURLOpener: (URL, String) throws -> Void
    private let urlOpener: (URL) throws -> Void
    private let localPathOpener: (URL) throws -> Void
    private let targetedLocalPathOpener: (URL, String) throws -> Void
    private let applicationOpener: (String) throws -> Void
    private let frontmostAppIdentifier: (PluginID) throws -> JSONValue

    public init(urlOpener: @escaping (URL) throws -> Void = { _ in throw PluginHostServiceError.unavailable("Opening links") },
                targetedURLOpener: @escaping (URL, String) throws -> Void = { _, _ in throw PluginHostServiceError.unavailable("Opening links in an App") },
                localPathOpener: @escaping (URL) throws -> Void = { _ in throw PluginHostServiceError.unavailable("Opening local paths") },
                targetedLocalPathOpener: @escaping (URL, String) throws -> Void = { _, _ in throw PluginHostServiceError.unavailable("Opening local paths in an App") },
                applicationOpener: @escaping (String) throws -> Void = { _ in throw PluginHostServiceError.unavailable("Opening applications") },
                frontmostAppIdentifier: @escaping (PluginID) throws -> JSONValue = { _ in throw PluginHostServiceError.unavailable("The App in front") }) {
        self.urlOpener = urlOpener
        self.targetedURLOpener = targetedURLOpener
        self.localPathOpener = localPathOpener
        self.targetedLocalPathOpener = targetedLocalPathOpener
        self.applicationOpener = applicationOpener
        self.frontmostAppIdentifier = frontmostAppIdentifier
    }

    func execute(_ request: PluginRuntimeHostServiceRequest, for package: PluginPackage,
                 action: ActionConfiguration) throws -> JSONValue {
        switch request.service {
        case .openLocalPath where request.operation == "open.application":
            // An application by path or bundle identifier, under the grant
            // that already lets a script launch one by its path.
            guard case .string(let application) = request.input,
                  !application.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  application.utf8.count <= OpenableLocalPath.maximumBytes else {
                throw PluginHostServiceError.invalidInput("open.application expects an application's path or bundle identifier")
            }
            try applicationOpener(application)
            return .null
        case .openLocalPath:
            let input = try OpenPathInput(request.input)
            if let application = input.application {
                try targetedLocalPathOpener(input.url, application)
            } else {
                try localPathOpener(input.url)
            }
            return .null
        case .openURL:
            let input = try OpenURLInput(request.input)
            if let application = input.application {
                try targetedURLOpener(input.url, application)
            } else {
                try urlOpener(input.url)
            }
            return .null
        case .identifyFrontmostApp:
            guard request.input == .null else {
                throw PluginHostServiceError.invalidInput("apps.frontmost takes no input")
            }
            return try frontmostAppIdentifier(package.manifest.id)
        default: throw PluginHostServiceError.unavailable("This Host Service is not in the HostWorkspaceServices module")
        }
    }
}
