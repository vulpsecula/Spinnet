import Foundation

public enum ScreenCaptureSource: String, Codable, CaseIterable, Equatable, Hashable {
    case area
    case fullScreen = "fullscreen"
    case window
}

public enum ScreenCaptureFormat: String, Codable, CaseIterable, Equatable, Hashable {
    case png
    case jpg
}

public struct ScreenCaptureRequest: Equatable, Hashable {
    public let source: ScreenCaptureSource
    public let copyToClipboard: Bool
    public let saveFolder: URL?
    public let saveFormat: ScreenshotSettings.FileFormat

    public init(source: ScreenCaptureSource, copyToClipboard: Bool, saveFolder: URL?,
                saveFormat: ScreenshotSettings.FileFormat) {
        self.source = source
        self.copyToClipboard = copyToClipboard
        self.saveFolder = saveFolder
        self.saveFormat = saveFormat
    }
}

public extension ScreenCaptureRequest {
    private static let keys: Set<String> = ["source", "copy_to_clipboard", "save"]

    /// A save may name only one of `configuredFolders`, so a Plugin can never
    /// pick its own destination.
    init(serviceInput json: JSONValue, configuredFolders: [String]) throws {
        let shape = "capture_screen expects source (area, fullscreen or window), copy_to_clipboard (a boolean) "
            + "and save (null, or folder and format: automatic, png or jpg)"
        guard case .object(let fields) = json, Set(fields.keys) == Self.keys,
              case .string(let rawSource) = fields["source"], let source = ScreenCaptureSource(rawValue: rawSource),
              case .bool(let copy) = fields["copy_to_clipboard"] else {
            throw PluginHostServiceError.invalidInput(shape)
        }
        switch fields["save"] {
        case .null?:
            guard copy else {
                throw PluginHostServiceError.invalidInput("capture_screen must copy to the clipboard, save to a folder, or both")
            }
            self.init(source: source, copyToClipboard: true, saveFolder: nil, saveFormat: .png)
        case .object(let save)? where Set(save.keys) == ["folder", "format"]:
            guard case .string(let path) = save["folder"],
                  case .string(let rawFormat) = save["format"],
                  let format = ScreenshotSettings.FileFormat(rawValue: rawFormat) else {
                throw PluginHostServiceError.invalidInput(shape)
            }
            guard configuredFolders.contains(path) else {
                throw PluginHostServiceError.invalidInput("save.folder must be a folder configured for this Action")
            }
            guard ScreenCaptureDestination.isUsableFolder(path) else {
                throw PluginHostServiceError.unavailable(
                    "The save folder is missing or cannot be written; choose it again in the Configuration Sheet"
                )
            }
            self.init(source: source, copyToClipboard: copy, saveFolder: ScreenCaptureDestination.url(for: path), saveFormat: format)
        default:
            throw PluginHostServiceError.invalidInput(shape)
        }
    }
}

public extension CommandDeclaration {
    func configuredFolders(in input: JSONValue) -> [String] {
        guard case .object(let values) = input else { return [] }
        return configurationFields.compactMap { field in
            guard field.kind == .folder, field.isUsed(by: values),
                  let key = field.key, case .string(let path) = values[key] else { return nil }
            return path
        }
    }
}

public struct ScreenshotSettings: Codable, Equatable {
    public enum AfterCapture: String, Codable, CaseIterable, Equatable {
        case copyToClipboard = "copy"
        case saveToFolder = "save"
        case copyAndSave = "copy_and_save"

        public var title: String {
            switch self {
            case .copyToClipboard: return "Copy to Clipboard"
            case .saveToFolder: return "Save to Folder"
            case .copyAndSave: return "Copy and Save"
            }
        }

        public var copies: Bool { self != .saveToFolder }
        public var saves: Bool { self != .copyToClipboard }
    }

    /// PNG and JPEG keep the raw values stored before Automatic existed.
    public enum FileFormat: String, Codable, CaseIterable, Equatable, Hashable {
        case automatic
        case png
        case jpeg = "jpg"

        public var title: String {
            switch self {
            case .automatic: return "Automatic"
            case .png: return "PNG"
            case .jpeg: return "JPEG"
            }
        }
    }

    public static let defaultsKey = "screenshots.settings"

    public var afterCapture: AfterCapture
    public var format: FileFormat
    public var saveFolder: String

    public init(afterCapture: AfterCapture = .copyToClipboard, format: FileFormat = .automatic, saveFolder: String = "~/Desktop") {
        self.afterCapture = afterCapture
        self.format = format
        self.saveFolder = saveFolder
    }

    public init(defaults: UserDefaults) {
        self = defaults.data(forKey: Self.defaultsKey).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self()
    }

    public func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    public var unavailableReason: ActionUnavailableReason? {
        afterCapture.saves && !ScreenCaptureDestination.isUsableFolder(saveFolder) ? .saveFolderUnavailable : nil
    }

    public static func applies(to action: ActionConfiguration) -> Bool {
        action.execution == .host && action.hostServiceID == "screen.capture"
    }

    public func unavailableReason(for action: ActionConfiguration) -> ActionUnavailableReason? {
        Self.applies(to: action) ? unavailableReason : nil
    }

    /// The folder may have gone since the Menu last looked.
    public func request(for source: ScreenCaptureSource) throws -> ScreenCaptureRequest {
        guard unavailableReason == nil else {
            throw PluginHostServiceError.unavailable(
                "The screenshot save folder is missing or cannot be written; choose it again in Screenshot Plugin Settings"
            )
        }
        return ScreenCaptureRequest(
            source: source, copyToClipboard: afterCapture.copies,
            saveFolder: afterCapture.saves ? ScreenCaptureDestination.url(for: saveFolder) : nil,
            saveFormat: format
        )
    }

    private enum CodingKeys: String, CodingKey {
        case afterCapture = "after_capture"
        case format
        case saveFolder = "save_folder"
    }
}

public enum ScreenCaptureDestination {
    public static func isUsableFolder(_ path: String) -> Bool {
        guard !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let resolved = url(for: path).path
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: resolved, isDirectory: &isDirectory)
            && isDirectory.boolValue
            && FileManager.default.isWritableFile(atPath: resolved)
    }

    static func url(for path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
    }
}

public enum ScreenshotContent {
    public static func suggestedFormat(rgba: [UInt8], width: Int, height: Int) -> ScreenCaptureFormat {
        guard width > 1, height > 1, rgba.count >= width * height * 4 else { return .png }
        var pairs = 0, unchanged = 0, smallSteps = 0
        func compare(_ a: Int, _ b: Int) {
            let step = max(abs(Int(rgba[a]) - Int(rgba[b])),
                           abs(Int(rgba[a + 1]) - Int(rgba[b + 1])),
                           abs(Int(rgba[a + 2]) - Int(rgba[b + 2])))
            pairs += 1
            if step == 0 { unchanged += 1 } else if step <= smallStep { smallSteps += 1 }
        }
        for y in 0..<(height - 1) {
            for x in 0..<(width - 1) {
                let offset = (y * width + x) * 4
                compare(offset, offset + 4)
                compare(offset, offset + width * 4)
            }
        }
        let changed = pairs - unchanged
        let busy = Double(unchanged) < Double(pairs) * 0.4
        let smooth = Double(changed) >= Double(pairs) * 0.05 && Double(smallSteps) >= Double(changed) * 0.5
        return busy || smooth ? .jpg : .png
    }

    private static let smallStep = 16
}
