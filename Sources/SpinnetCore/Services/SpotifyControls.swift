import Foundation

/// Typed Spotify playback, volume, position and track operations.
public enum SpotifyControls {
    public static let member = PluginInterfaceMember.behaviour("spotify_controls")
    public static let members = [member]
    public static let operationNames: Set<String> = ["play_pause", "volume", "set_volume", "adjust_volume", "next_checked",
        "toggle_shuffle", "toggle_repeat", "adjust_position", "play_track"]

    public static func family(for operation: String) -> String? {
        guard operationNames.contains(operation) else { return nil }
        return operation == "volume" ? "playback_read" : "playback_control"
    }

    /// Validates typed, finite, integral native input without accepting text or
    /// truncating fractions. The result is never AppleScript or shell source.
    public static func integerArgument(operation: String, arguments: [String: JSONValue]) throws -> Int? {
        let key: String
        let range: ClosedRange<Double>
        switch operation {
        case "set_volume": key = "volume"; range = 0...100
        case "adjust_volume": key = "delta"; range = -100...100
        case "adjust_position": key = "delta"; range = -3600...3600
        case "play_track": return nil
        default:
            guard operationNames.contains(operation), arguments.isEmpty else {
                throw PluginHostServiceError.invalidInput("Spotify \(operation) takes no arguments")
            }
            return nil
        }
        guard arguments.count == 1, case .number(let value)? = arguments[key],
              value.isFinite, value.rounded(.towardZero) == value, range.contains(value) else {
            throw PluginHostServiceError.invalidInput("Spotify \(operation) needs integer \(key) from \(Int(range.lowerBound)) to \(Int(range.upperBound))")
        }
        return Int(value)
    }

    /// The Spotify URI `play_track` starts, and nothing for the others. Only
    /// a complete URI of a kind Spotify plays passes.
    public static func textArgument(operation: String, arguments: [String: JSONValue]) throws -> String {
        guard operation == "play_track" else { return "" }
        guard arguments.count == 1, case .string(let uri)? = arguments["uri"],
              uri.range(of: "^spotify:(track|album|playlist|artist|episode|show):[A-Za-z0-9]{22}\\z",
                        options: .regularExpression) != nil else {
            throw PluginHostServiceError.invalidInput(
                "Spotify play_track needs the uri of a track, album, playlist, artist, episode or show")
        }
        return uri
    }
}
