import AppKit
import SpinnetCore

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
