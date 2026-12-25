import AppKit
import SpinnetCore

/// Opens a Deep Link Template's link, already checked against the Plugin's
/// scope and filled in, only in the application the manifest declares and
/// without bringing it forward (ADR 0012).
struct DeepLinkOpener {
    /// The App macOS opens a link in.
    struct Handler {
        let application: URL
        let bundleID: String?
    }

    private let applicationURL: (String) -> URL?
    private let handler: (URL) -> Handler?
    private let open: (_ link: URL, _ application: URL, _ activatesApplication: Bool) -> Bool

    init(
        applicationURL: @escaping (String) -> URL?,
        handler: @escaping (URL) -> Handler?,
        open: @escaping (_ link: URL, _ application: URL, _ activatesApplication: Bool) -> Bool
    ) {
        self.applicationURL = applicationURL
        self.handler = handler
        self.open = open
    }

    init(workspace: NSWorkspace = .shared) {
        self.init(
            applicationURL: { workspace.urlForApplication(withBundleIdentifier: $0) },
            handler: { link in
                workspace.urlForApplication(toOpen: link).map {
                    Handler(application: $0, bundleID: Bundle(url: $0)?.bundleIdentifier)
                }
            },
            open: { link, application, activatesApplication in
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = activatesApplication
                // In the App that was checked, whatever takes over the scheme meanwhile.
                workspace.open([link], withApplicationAt: application, configuration: configuration) { _, error in
                    if let error {
                        // The error can name the filled-in link, which may hold the
                        // user's text, so it stays private.
                        HostLog.deepLink.error("A deep link was not accepted: \(error.localizedDescription, privacy: .private)")
                    }
                }
                // The modern NSWorkspace API reports launch failures asynchronously.
                // Installation and handler identity were checked before this call.
                return true
            }
        )
    }

    func open(_ link: DeepLink) throws {
        let application = link.applicationName
        guard applicationURL(link.bundleID) != nil else {
            throw PluginHostServiceError.externalAppMissing(localized("Install \(application) to use \(application) Commands"))
        }
        // The scheme must belong to the declared app, so a template cannot
        // reach whichever other app registered it.
        guard let handler = handler(link.url), let bundleID = handler.bundleID,
              AppScriptDeclaration.canonicalBundleID(bundleID) == AppScriptDeclaration.canonicalBundleID(link.bundleID) else {
            throw PluginHostServiceError.externalAppOperationUnsupported(
                localized("\(application) does not open \(link.url.scheme ?? ""): links; update \(application) or turn on its URL scheme in its settings, then try again")
            )
        }
        // Preserve the frontmost application, so a link that acts on its
        // window or scroll position sees the app that opened Runtime Mode.
        guard open(link.url, handler.application, false) else {
            throw PluginHostServiceError.failed("\(application) did not accept the link")
        }
    }
}
