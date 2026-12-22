import AppKit
import SpinnetCore

/// Sends one Apple Event that a Reviewed App Interface has already checked:
/// its handler, told to its application, with one text argument. The Plugin
/// helper never receives Apple Events or scripting authority, and nothing
/// here knows which application it is talking to beyond the request.
struct AppleEventSender {
    func send(_ request: AppleEventRequest) throws {
        guard let script = NSAppleScript(source: Self.appleScriptSource(for: request)) else {
            throw PluginHostServiceError.failed("The \(request.applicationName) request could not be created")
        }

        var errorInfo: NSDictionary?
        if let reply = script.executeAndReturnError(&errorInfo) as NSAppleEventDescriptor? {
            if let refusal = Self.refusal(in: reply.stringValue, for: request) { throw refusal }
            return
        }
        throw Self.error(
            number: (errorInfo?["NSAppleScriptErrorNumber"] as? NSNumber)?.intValue, // Not localized: an AppleScript error key
            message: errorInfo?["NSAppleScriptErrorMessage"] as? String, // Not localized: an AppleScript error key
            for: request
        )
    }

    /// The failure an application reports inside a successful reply, as Bob
    /// does with `{"error": {"code", "message"}}`. The Host wrote the request,
    /// so a parameter the application does not know is an operation its
    /// version lacks.
    static func refusal(in reply: String?, for request: AppleEventRequest) -> PluginHostServiceError? {
        guard let reply, let fields = try? JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any],
              let failure = fields["error"] as? [String: Any] else { return nil }
        let isUnknown = failure["code"] as? String == "invalidParameter" // Not localized: Bob's error code
        return error(number: isUnknown ? -1708 : nil, message: failure["message"] as? String, for: request)
    }

    /// The failure for an AppleScript error, with guidance naming the
    /// application.
    static func error(number: Int?, message: String?, for request: AppleEventRequest) -> PluginHostServiceError {
        let application = request.applicationName
        switch number {
        case -1743:
            return .automationPermissionDenied(application)
        case -1708:
            return .externalAppOperationUnsupported(
                localized("This \(application) version does not support the requested operation; update \(application) and try again")
            )
        case -600, -10814:
            return .externalAppMissing(localized("Install \(application) to use \(application) Commands"))
        default:
            let message = (message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return .failed(message.isEmpty
                ? "\(application) did not accept the request" // Not localized: a Host Service failure returned to the Plugin
                : "\(application) rejected the request: \(message)") // Not localized: a Host Service failure returned to the Plugin
        }
    }

    /// The handler comes from the Host's own Reviewed App Interface; the
    /// bundle identifier and the argument are string literals.
    static func appleScriptSource(for request: AppleEventRequest) -> String {
        let source = "tell application id \(appleScriptLiteral(request.bundleID)) to \(request.handler) \(appleScriptLiteral(request.argument))" // Not localized: AppleScript source
        return request.activatesApplication ? source + "\ntell application id \(appleScriptLiteral(request.bundleID)) to activate" : source // Not localized: AppleScript source
    }

    /// AppleScript text literals use backslash escapes for quotes, backslashes,
    /// tabs, carriage returns, and line feeds. JSONSerialization has already
    /// escaped JSON controls; this second encoding keeps the full JSON string a
    /// value in AppleScript source instead of executable code.
    static func appleScriptLiteral(_ value: String) -> String {
        var result = "\""
        for character in value {
            switch character {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\t": result += "\\t"
            case "\r": result += "\\r"
            case "\n": result += "\\n"
            default: result.append(character)
            }
        }
        result += "\""
        return result
    }
}
