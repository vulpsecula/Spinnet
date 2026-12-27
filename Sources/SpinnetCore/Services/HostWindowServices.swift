import Foundation

public struct HostWindowServices {
    private let focusedWindowProvider: () throws -> FocusedWindow
    private let focusedWindowFrameSetter: (WindowRect) throws -> Void
    private let focusedWindowFullScreenToggler: () throws -> Void
    private let focusedWindowFrameRestorer: () throws -> Void
    private let focusedWindowPinToggler: (PluginID) throws -> Void
    private let filePanelNavigator: (URL) throws -> Bool

    public init(focusedWindowProvider: @escaping () throws -> FocusedWindow = { throw PluginHostServiceError.unavailable("Focused window") },
                focusedWindowFrameSetter: @escaping (WindowRect) throws -> Void = { _ in throw PluginHostServiceError.unavailable("Focused window") },
                focusedWindowFullScreenToggler: @escaping () throws -> Void = { throw PluginHostServiceError.unavailable("Focused window") },
                focusedWindowFrameRestorer: @escaping () throws -> Void = { throw PluginHostServiceError.unavailable("Focused window") },
                focusedWindowPinToggler: @escaping (PluginID) throws -> Void = { _ in throw PluginHostServiceError.unavailable("Focused window") },
                filePanelNavigator: @escaping (URL) throws -> Bool = { _ in throw PluginHostServiceError.unavailable("Open and Save panels") }) {
        self.focusedWindowProvider = focusedWindowProvider
        self.focusedWindowFrameSetter = focusedWindowFrameSetter
        self.focusedWindowFullScreenToggler = focusedWindowFullScreenToggler
        self.focusedWindowFrameRestorer = focusedWindowFrameRestorer
        self.focusedWindowPinToggler = focusedWindowPinToggler
        self.filePanelNavigator = filePanelNavigator
    }

    func execute(_ request: PluginRuntimeHostServiceRequest, for package: PluginPackage,
                 action: ActionConfiguration) throws -> JSONValue {
        switch request.service {
        case .readFocusedWindow:
            guard request.input == .null else {
                throw PluginHostServiceError.invalidInput("read_focused_window expects null")
            }
            return try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(focusedWindowProvider()))
        case .setFocusedWindowFrame:
            guard let frame = WindowRect(json: request.input) else {
                throw PluginHostServiceError.invalidInput(
                    "set_focused_window_frame expects x, y, width, and height, with a positive size"
                )
            }
            try focusedWindowFrameSetter(frame)
            return .null
        case .toggleFocusedWindowFullScreen:
            guard request.input == .null else {
                throw PluginHostServiceError.invalidInput("toggle_focused_window_full_screen expects null")
            }
            try focusedWindowFullScreenToggler()
            return .null
        case .restoreFocusedWindowFrame:
            guard request.input == .null else {
                throw PluginHostServiceError.invalidInput("restore_focused_window_frame expects null")
            }
            try focusedWindowFrameRestorer()
            return .null
        case .toggleFocusedWindowPin:
            guard request.input == .null else {
                throw PluginHostServiceError.invalidInput("toggle_focused_window_pin expects null")
            }
            try focusedWindowPinToggler(package.manifest.id)
            return .null
        case .goToFolderInFilePanel:
            let input = try OpenPathInput(request.input)
            guard input.application == nil else {
                throw PluginHostServiceError.invalidInput("window.goToFolder expects only a path")
            }
            return .object(["shown": .bool(try filePanelNavigator(input.url))])
        default: throw PluginHostServiceError.unavailable("This Host Service is not in the HostWindowServices module")
        }
    }
}
