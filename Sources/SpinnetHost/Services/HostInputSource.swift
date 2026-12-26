import Carbon
import Foundation

enum HostInputSource {
    static func isInputMethodSelected() -> Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else { return false }
        let type = Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue()
        return !CFEqual(type, kTISTypeKeyboardLayout)
    }
}
