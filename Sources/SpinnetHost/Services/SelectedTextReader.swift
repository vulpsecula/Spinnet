import AppKit
import SpinnetCore

/// The Host's one way to read the focused App's selected text, shared by
/// every Host Service and Command that needs it. Accessibility comes first;
/// when the App exposes no selection to it, a targeted Command-C follows,
/// whose clipboard change is read and then undone (see
/// `SelectedTextCopyFallback`).
final class SelectedTextReader {
    private let copyFallback: SelectedTextCopyFallback<AppKitSelectedTextCopyClient>

    init(clipboardObservationGate: ClipboardObservationGate) {
        copyFallback = SelectedTextCopyFallback(
            client: AppKitSelectedTextCopyClient(),
            observationGate: clipboardObservationGate
        )
    }

    func read() throws -> String {
        guard AXIsProcessTrusted() else {
            throw PluginHostServiceError.systemPermissionDenied(.accessibility)
        }
        return try SelectedTextReadResolver.readSelectedText(
            accessibilityRead: { try SelectedTextLookup().read(using: AppKitSelectedTextAXClient()) },
            clipboardCopyFallback: { try copyFallback.readSelectedText() }
        )
    }
}
