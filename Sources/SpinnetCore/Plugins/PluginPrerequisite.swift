public struct PluginPrerequisite: Equatable, Sendable {
    public enum Kind: Equatable, Hashable, Sendable {
        case externalApp(bundleID: String, displayName: String)
        case systemPermission(PluginSystemPermission)
    }

    public let kind: Kind
    public let commandIDs: [CommandID]
    public let isSatisfied: Bool

    public var reason: ActionUnavailableReason {
        switch kind {
        case .externalApp(_, let name): return .externalAppMissing(name)
        case .systemPermission(.accessibility): return .systemPermissionDenied
        case .systemPermission(.screenRecording): return .screenRecordingDenied
        }
    }
}
