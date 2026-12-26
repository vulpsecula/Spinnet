import AppKit
import SpinnetWindowing
import SpinnetCore

struct ClipboardHistoryPaster {
    var pasteboard: NSPasteboard = .general
    var isTrusted: () -> Bool = { AXIsProcessTrusted() }
    var sendPaste: () -> Bool = { AppKitHostCommandAdapter().pasteText() }

    func paste(_ items: [ClipboardHistoryRestoredItem], into target: NSRunningApplication?,
               completion: @escaping (String?) -> Void) {
        guard write(items) else { completion(localized("The clipboard could not be updated")); return }
        guard let target, !target.isTerminated else { completion(localized("Copied to the clipboard")); return }
        guard isTrusted() else {
            HostScreenPresence.activate(target)
            if NSApp.keyWindow != nil { NSApp.deactivate() }
            completion(localized("Copied to the clipboard. Allow Accessibility to paste automatically."))
            return
        }
        HostScreenPresence.activate(target)
        // A non-activating pinned panel can hold the keyboard even while
        // the target is already frontmost. Give it up before sending Paste.
        if NSApp.keyWindow != nil { NSApp.deactivate() }
        waitUntilFrontmost(target, deadline: Date().addingTimeInterval(1)) { active in
            guard active else { completion(localized("Copied to the clipboard")); return }
            completion(sendPaste() ? nil : localized("Copied to the clipboard"))
        }
    }

    func write(_ items: [ClipboardHistoryRestoredItem]) -> Bool {
        let pasteboardItems = items.map { item -> NSPasteboardItem in
            let pasteboardItem = NSPasteboardItem()
            for representation in item.representations {
                pasteboardItem.setData(representation.data, forType: .init(representation.format))
            }
            return pasteboardItem
        }
        pasteboard.clearContents()
        return pasteboard.writeObjects(pasteboardItems)
    }

    /// Activation is asynchronous; a keystroke sent before the target is
    /// frontmost would land in Spinnet instead.
    private func waitUntilFrontmost(_ target: NSRunningApplication, deadline: Date,
                                    then: @escaping (Bool) -> Void) {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier,
           NSApp.keyWindow == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                then(NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier
                     && NSApp.keyWindow == nil)
            }
        } else if Date() >= deadline {
            then(false)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                waitUntilFrontmost(target, deadline: deadline, then: then)
            }
        }
    }
}
