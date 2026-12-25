import Combine
import Foundation
import SpinnetCore

/// The run through Spinnet the Welcome Guide ends with: the user opens the
/// Menu with their own trigger and runs Actions on it. Nothing here opens
/// the Menu or runs an Action; the Host reports what the user really did.
final class WelcomeGuidePracticeModel: ObservableObject {
    enum Part: Equatable {
        case openMenu
        /// Runs Copy Selected Text on the practice text.
        case copy
        /// Runs Paste into the empty box.
        case paste
        /// Runs Smart Jump on a text with a link in it.
        case openLink
        /// Runs whatever is on a Menu without any of the Plugins above.
        case runAnything
    }

    @Published private(set) var parts: [Part] = [.openMenu]
    @Published private(set) var done: [Part] = []

    /// The clipboard's change count as Copy Selected Text started; the copy
    /// has arrived once it has moved on.
    private var clipboardBeforeCopy: Int?
    /// Paste was chosen on the Menu, so what comes into the box is its text
    /// rather than the user's typing.
    private var pasteStarted = false
    private let clipboardChangeCount: () -> Int

    init(clipboardChangeCount: @escaping () -> Int) {
        self.clipboardChangeCount = clipboardChangeCount
    }

    /// The part the user is on, nil once every part is done.
    var current: Part? { parts.first { !done.contains($0) } }
    /// An Action was run to its end, rather than the Menu only opened.
    var ranAction: Bool { done.contains { [.paste, .openLink, .runAnything].contains($0) } }
    var awaitsCopy: Bool { clipboardBeforeCopy != nil && !done.contains(.copy) }

    func reset() {
        done = []
        clipboardBeforeCopy = nil
        pasteStarted = false
    }

    /// What the Menu holds decides the parts; what is done stays done.
    func setParts(_ parts: [Part]) {
        if self.parts != parts { self.parts = parts }
    }

    func menuDidOpen() { finish(.openMenu) }

    func actionWillRun(of pluginID: PluginID) {
        if pluginID == OfficialPlugin.copySelectedText, parts.contains(.copy) {
            clipboardBeforeCopy = clipboardChangeCount()
        }
        if pluginID == OfficialPlugin.paste, parts.contains(.paste) { pasteStarted = true }
        if pluginID == OfficialPlugin.smartJump { finish(.openLink) }
        finish(.runAnything)
    }

    /// Whether the copy that was started has reached the clipboard. Only the
    /// change count is read, never what is on the clipboard.
    func checkCopy() {
        guard awaitsCopy, let clipboardBeforeCopy, clipboardChangeCount() != clipboardBeforeCopy else { return }
        finish(.copy)
    }

    func boxDidChange(to text: String) {
        checkCopy()
        guard pasteStarted, done.contains(.copy), !text.isEmpty else { return }
        finish(.paste)
    }

    private func finish(_ part: Part) {
        guard parts.contains(part), !done.contains(part) else { return }
        done.append(part)
    }
}

/// What the practice needs to know of the default Menu.
struct WelcomeGuideMenu: Equatable {
    var slotCount = 8
    /// The first Slots, from 0, whose Primary Action is the Plugin's.
    var copySlot: Int?
    var pasteSlot: Int?
    var openLinkSlot: Int?
    var isEmpty = true

    func practiceParts(accessibilityGranted: Bool) -> [WelcomeGuidePracticeModel.Part] {
        var parts: [WelcomeGuidePracticeModel.Part] = []
        if copySlot != nil, pasteSlot != nil { parts += [.copy, .paste] }
        if openLinkSlot != nil { parts.append(.openLink) }
        // They reach the App through Accessibility.
        if !parts.isEmpty { return accessibilityGranted ? [.openMenu] + parts : [.openMenu] }
        return isEmpty ? [.openMenu] : [.openMenu, .runAnything]
    }

    func slot(for part: WelcomeGuidePracticeModel.Part) -> Int? {
        switch part {
        case .copy: copySlot
        case .paste: pasteSlot
        case .openLink: openLinkSlot
        case .openMenu, .runAnything: nil
        }
    }
}
