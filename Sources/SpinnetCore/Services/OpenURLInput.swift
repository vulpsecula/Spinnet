import Foundation

/// `open.url`'s input: a link, and the App to open it in when it names one.
public struct OpenURLInput {
    public let url: URL
    public let application: String?

    public init(_ input: JSONValue) throws {
        let (text, application) = try targetedOpenMembers(of: input, primary: "url", operation: "open.url")
        url = try OpenableURL.validate(text)
        self.application = application
    }
}

/// `open.path`'s input: a local path, and the App to open it in when it
/// names one.
public struct OpenPathInput {
    public let url: URL
    public let application: String?

    public init(_ input: JSONValue) throws {
        let (text, application) = try targetedOpenMembers(of: input, primary: "path", operation: "open.path")
        url = try OpenableLocalPath.validate(text)
        self.application = application
    }
}

/// Whether `input` asks `operation` to open something in a named App, which
/// is then checked whole. Any other input follows the operation's usual rules.
func namesApplicationToOpenIn(_ operation: String, _ input: JSONValue) throws -> Bool {
    guard case .object(let fields) = input, fields["application"] != nil else { return false }
    switch operation {
    case "open.url": _ = try OpenURLInput(input)
    case "open.path": _ = try OpenPathInput(input)
    default: return false
    }
    return true
}

private func targetedOpenMembers(of input: JSONValue, primary: String, operation: String) throws -> (String, application: String?) {
    if case .string(let text) = input { return (text, nil) }
    guard case .object(let fields) = input, Set(fields.keys).isSubset(of: [primary, "application"]),
          case .string(let text)? = fields[primary] else {
        throw PluginHostServiceError.invalidInput("Invalid \(operation) input")
    }
    guard let target = fields["application"] else { return (text, nil) }
    guard case .string(let application) = target,
          !application.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          application.utf8.count <= OpenableLocalPath.maximumBytes else {
        throw PluginHostServiceError.invalidInput("Invalid application path or bundle identifier")
    }
    return (text, application)
}
