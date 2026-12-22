import AppKit
import SpinnetWindowing
import Carbon
import ImageIO
import SpinnetCore
import UniformTypeIdentifiers

/// What the detail window shows of one copy, read from its restored payloads:
/// an image to zoom and scroll, or text to edit.
enum ClipboardHistoryDetail: Equatable {
    case image(Data)
    /// Saving the text back keeps only the text, so the window says when the
    /// copy holds anything else: rich text, a link's other format, more items.
    case text(String, dropsOtherFormats: Bool)

    private static let plainFormats: Set<String> = ["public.utf8-plain-text", "public.url"]

    /// Whether a copy has a detail to open, judged from what its row shows.
    static func opens(_ copy: ClipboardHistoryCopy) -> Bool {
        copy.representations.contains { [.image, .text, .url, .richText].contains($0.contentType) }
    }

    /// Images win; otherwise the plain text of each item, or text read out of
    /// its rich text. Files and other data have no detail.
    init?(restoring items: [ClipboardHistoryRestoredItem]) {
        let representations = items.flatMap(\.representations)
        if let image = representations.first(where: { UTType($0.format)?.conforms(to: .image) == true }) {
            self = .image(image.data)
            return
        }
        let texts = items.compactMap(Self.text(of:))
        guard !texts.isEmpty else { return nil }
        self = .text(texts.joined(separator: "\n"),
                     dropsOtherFormats: items.count > 1 || representations.contains { !Self.plainFormats.contains($0.format) })
    }

    /// The copy's image scaled down to `longestEdge` pixels, for a row that
    /// shows more than the stored thumbnail holds; nil when it has no image.
    static func preview(restoring items: [ClipboardHistoryRestoredItem], longestEdge: Int) -> CGImage? {
        guard let data = items.flatMap(\.representations)
                .first(where: { UTType($0.format)?.conforms(to: .image) == true })?.data,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: longestEdge
              ] as CFDictionary) else { return nil }
        return image
    }

    private static func text(of item: ClipboardHistoryRestoredItem) -> String? {
        let formats = Dictionary(item.representations.map { ($0.format, $0.data) }) { first, _ in first }
        for format in ["public.utf8-plain-text", "public.url", ClipboardMarkdown.format, "public.markdown"] {
            if let data = formats[format], let text = String(data: data, encoding: .utf8) { return text }
        }
        let documents: [(String, NSAttributedString.DocumentType)] = [("public.rtf", .rtf), ("com.apple.flat-rtfd", .rtfd), ("public.html", .html)]
        for (format, type) in documents {
            if let data = formats[format],
               let text = try? NSAttributedString(data: data, options: [.documentType: type], documentAttributes: nil).string {
                return text
            }
        }
        return nil
    }
}

/// What the detail window can do with its copy.
struct ClipboardHistoryDetailActions {
    /// Puts the copy back as it was retained; `true` also pastes it.
    var restoreOriginal: (_ paste: Bool) -> Void
    /// Puts edited text on the clipboard; `true` also pastes it.
    var restoreText: (String, _ paste: Bool) -> Void
    /// Saves edited text over the copy, or as a new copy, and reports a failure.
    var save: (String, _ asNew: Bool, _ completion: @escaping (String?) -> Void) -> Void
    /// Stops a closing detail from returning focus to history before Paste.
    var willPaste: () -> Void = {}
}

/// One copy's detail, in a window of its own beside Clipboard History.
final class ClipboardHistoryDetailWindow: NSWindowController, NSWindowDelegate {
    var onClose: () -> Void = {}

    /// `application` is the App it was copied from; `source` adds when, and
    /// is shown under its content.
    init(title: String, application: String, source: String, detail: ClipboardHistoryDetail, actions: ClipboardHistoryDetailActions) {
        let window = ClipboardHistoryDetailPanel(contentRect: NSRect(x: 0, y: 0, width: 492, height: 340),
                                                 styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init(window: window)
        window.title = title
        window.isReleasedWhenClosed = false
        window.becomesKeyOnlyIfNeeded = true
        window.hidesOnDeactivate = false
        window.delegate = self
        window.minSize = NSSize(width: 360, height: 280)
        // The Host title bar, as on the Clipboard History board: Close at
        // the left and the title centred, drawn by the view.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        let close: () -> Void = { [weak self] in self?.close() }
        let content: NSView
        switch detail {
        case .image(let data):
            content = ClipboardHistoryImageDetailContentView(image: NSImage(data: data), source: source, restore: { paste in
                if paste { actions.willPaste(); close() }
                actions.restoreOriginal(paste)
            })
        case .text(let text, let dropsOtherFormats):
            content = ClipboardHistoryTextDetailContentView(
                original: text, dropsOtherFormats: dropsOtherFormats, source: source,
                restore: { text, paste in
                    if paste { actions.willPaste(); close() }
                    actions.restoreText(text, paste)
                },
                save: { text, asNew, completion in
                    actions.save(text, asNew) { error in
                        if error == nil { close() }
                        completion(error)
                    }
                })
        }
        let heading: String
        switch detail {
        case .text:
            heading = localized("Text from \(application)")
        case .image(let data):
            if let rep = NSImage(data: data)?.representations.first {
                heading = localized("Image, \(rep.pixelsWide) × \(rep.pixelsHigh)")
            } else {
                heading = title
            }
        }
        let root = ClipboardHistoryDetailContentView(title: heading, content: content, close: close)
        window.contentView = root
        window.initialFirstResponder = root
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// A detail shares its history's Pin: it must not sit underneath the
    /// floating history while the user is trying to edit it.
    var floats: Bool {
        get { (window as? NSPanel)?.isFloatingPanel ?? false }
        set {
            (window as? NSPanel)?.isFloatingPanel = newValue
            window?.level = newValue ? .floating : .normal
            if window?.isVisible == true { window?.orderFrontRegardless() }
        }
    }

    /// Shows the detail beside the list without taking the keyboard, as Quick
    /// Look does, so Space in the list closes it again. It takes the keyboard
    /// only when the user clicks into its text.
    func present() {
        window?.makeFirstResponder(nil)
        window?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        if let window { window.parent?.removeChildWindow(window) }
        onClose()
    }
}

/// Closes on Space, as Quick Look does, when nothing in it takes the key, and
/// on Escape from anywhere in it.
private final class ClipboardHistoryDetailPanel: HostPanel {
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == UInt16(kVK_Space), modifiers.isEmpty || modifiers == .function {
            close()
        } else if event.keyCode == UInt16(kVK_Escape) {
            close()
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { close() }
}

/// Fits the image once the window has laid it out, when there is a size to
/// fit it to.
final class ClipboardHistoryFittingScrollView: NSScrollView {
    var onFirstLayout: (() -> Void)?

    override func layout() {
        super.layout()
        guard contentSize.width > 0, contentSize.height > 0, let fit = onFirstLayout else { return }
        onFirstLayout = nil
        DispatchQueue.main.async(execute: fit)
    }
}

/// Keeps an image smaller than the window in its middle rather than its corner.
final class ClipboardHistoryCenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var bounds = super.constrainBoundsRect(proposedBounds)
        guard let document = documentView?.frame else { return bounds }
        if bounds.width > document.width { bounds.origin.x = (document.width - bounds.width) / 2 }
        if bounds.height > document.height { bounds.origin.y = (document.height - bounds.height) / 2 }
        return bounds
    }
}
