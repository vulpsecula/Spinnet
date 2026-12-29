import Combine
import Foundation
import SpinnetCore

final class WelcomeGuidePracticeModel: ObservableObject {
    enum Part: Equatable {
        case selectText
        case openMenu
        case copy
        case paste
        case openLink
        case runAnything
    }

    @Published private(set) var parts: [Part] = [.openMenu]
    @Published private(set) var done: [Part] = []

    private var clipboardBeforeCopy: Int?
    private var pasteStarted = false
    private let clipboardChangeCount: () -> Int

    init(clipboardChangeCount: @escaping () -> Int) {
        self.clipboardChangeCount = clipboardChangeCount
    }

    var current: Part? { parts.first { !done.contains($0) } }
    var firstAction: Part? { parts.first { $0 != .selectText && $0 != .openMenu } }
    var ranAction: Bool { done.contains { [.paste, .openLink, .runAnything].contains($0) } }
    var awaitsCopy: Bool { clipboardBeforeCopy != nil && !done.contains(.copy) }

    func reset() {
        done = []
        clipboardBeforeCopy = nil
        pasteStarted = false
    }

    func setParts(_ parts: [Part]) {
        if self.parts != parts { self.parts = parts }
    }

    /// Clearing the selection before the first Action leaves it nothing to
    /// work on, so the part opens again.
    func selectionDidChange(hasText: Bool) {
        if hasText { finish(.selectText) }
        else if let firstAction, !done.contains(firstAction) { done.removeAll { $0 == .selectText } }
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

struct WelcomeGuideMenu: Equatable {
    var slotCount = 8
    var copySlot: Int?
    var pasteSlot: Int?
    var openLinkSlot: Int?
    var isEmpty = true

    func practiceParts(accessibilityGranted: Bool) -> [WelcomeGuidePracticeModel.Part] {
        var parts: [WelcomeGuidePracticeModel.Part] = []
        if copySlot != nil, pasteSlot != nil { parts += [.copy, .paste] }
        if openLinkSlot != nil { parts.append(.openLink) }
        if !parts.isEmpty { return accessibilityGranted ? [.selectText, .openMenu] + parts : [.openMenu] }
        return isEmpty ? [.openMenu] : [.openMenu, .runAnything]
    }

    func slot(for part: WelcomeGuidePracticeModel.Part) -> Int? {
        switch part {
        case .copy: copySlot
        case .paste: pasteSlot
        case .openLink: openLinkSlot
        case .selectText, .openMenu, .runAnything: nil
        }
    }
}
