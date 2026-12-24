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

    /// Whether that detail is an image.
    static func opensImage(_ copy: ClipboardHistoryCopy) -> Bool {
        ClipboardHistoryCopyPresentation(copy: copy).primary?.contentType == .image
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

/// One copy's detail, in a window of its own beside Clipboard History. An
/// image window can go on to another copy's image.
final class ClipboardHistoryDetailWindow: NSWindowController, NSWindowDelegate {
    /// What the window shows: a copy, read from its payloads.
    struct Content {
        var title: String
        /// The App it was copied from; `source` adds when, and is shown
        /// under its content.
        var application: String
        var source: String
        var detail: ClipboardHistoryDetail
        var actions: ClipboardHistoryDetailActions
    }

    var onClose: () -> Void = {}
    /// The copy on show, and the one being read to take its place.
    var copyID: UUID?
    var requestedID: UUID?
    /// The most of the screen's width and height an image window opens to;
    /// the user makes it larger.
    private static let openingShare: CGFloat = 0.75
    /// Once the user has sized the window, every image keeps to that size.
    private var isUserSized = false
    private let stepper: ClipboardHistoryImageDetailContentView.Stepper?
    private var imageView: ClipboardHistoryImageDetailContentView?
    var showsImage: Bool { imageView != nil }

    /// `screen` is the one an image window may fill.
    init(_ content: Content, screen: NSScreen? = nil, stepper: ClipboardHistoryImageDetailContentView.Stepper? = nil) {
        self.stepper = stepper
        // Like the history, it takes keys without taking the front from the
        // App a paste goes to.
        let window = ClipboardHistoryDetailPanel(contentRect: NSRect(x: 0, y: 0, width: 492, height: 340),
                                                 styleMask: [.titled, .closable, .resizable, .miniaturizable, .nonactivatingPanel],
                                                 backing: .buffered, defer: false)
        super.init(window: window)
        window.isReleasedWhenClosed = false
        window.becomesKeyOnlyIfNeeded = true
        window.hidesOnDeactivate = false
        window.delegate = self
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
        window.onStep = { [weak self] in self?.step($0) ?? false }
        window.center()
        show(content, screen: screen, center: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// Shows another copy in the same window, around the same centre.
    func show(_ content: Content) {
        guard let window else { return }
        show(content, screen: window.screen, center: NSPoint(x: window.frame.midX, y: window.frame.midY))
    }

    private func show(_ content: Content, screen: NSScreen?, center: NSPoint?) {
        guard let window else { return }
        window.title = content.title
        let close: () -> Void = { [weak self] in self?.close() }
        let actions = content.actions
        let view: NSView
        let heading: String
        var frame: NSRect?
        switch content.detail {
        case .image(let data):
            let image = NSImage(data: data)
            let screen = screen ?? window.screen ?? .main
            let size = image.map { ClipboardHistoryImageFit.actualSize(of: $0, backingScale: screen?.backingScaleFactor ?? 1) }
            let imageView = ClipboardHistoryImageDetailContentView(image: image, actualSize: size, source: content.source, stepper: stepper) { paste in
                if paste { actions.willPaste(); close() }
                actions.restoreOriginal(paste)
            }
            self.imageView = imageView
            view = imageView
            let smallest = ClipboardHistoryImageDetailContentView.smallestSize
            window.minSize = NSSize(width: smallest.width, height: smallest.height + HostStyle.titleBarHeight)
            if !isUserSized, let visible = screen?.visibleFrame { frame = Self.frame(for: size ?? .zero, center: center, in: visible) }
            if let rep = image?.representations.first {
                heading = localized("Image, \(rep.pixelsWide) × \(rep.pixelsHigh)")
            } else {
                heading = content.title
            }
        case .text(let text, let dropsOtherFormats):
            imageView = nil
            window.minSize = NSSize(width: 360, height: 280)
            heading = localized("Text from \(content.application)")
            view = ClipboardHistoryTextDetailContentView(
                original: text, dropsOtherFormats: dropsOtherFormats, source: content.source,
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
        let root = ClipboardHistoryDetailContentView(title: heading, content: view, close: close)
        if let frame { window.setFrame(frame, display: false) }
        root.frame = NSRect(origin: .zero, size: window.frame.size)
        window.contentView = root
        window.initialFirstResponder = root
        window.makeFirstResponder(nil)
    }

    /// An image's window: the image at its actual size, or as large as
    /// `openingShare` of the screen holds, in the middle of the screen or
    /// around `center`.
    static func frame(for image: NSSize, center: NSPoint?, in visible: NSRect) -> NSRect {
        let smallest = ClipboardHistoryImageDetailContentView.smallestSize
        let chrome = ClipboardHistoryImageDetailContentView.chrome
        let top = HostStyle.titleBarHeight
        let available = visible.insetBy(dx: HostStyle.panelSurfaceInset, dy: HostStyle.panelSurfaceInset)
        let room = ClipboardHistoryImageFit.room(
            for: image,
            largest: NSSize(width: (visible.width * openingShare).rounded() - chrome.width,
                            height: (visible.height * openingShare).rounded() - chrome.height - top),
            smallest: NSSize(width: smallest.width - chrome.width, height: smallest.height - chrome.height))
        let size = NSSize(width: room.width + chrome.width, height: room.height + chrome.height + top)
        let center = center ?? NSPoint(x: visible.midX, y: visible.midY)
        return NSRect(x: max(available.minX, min(available.maxX - size.width, (center.x - size.width / 2).rounded())),
                      y: max(available.minY, min(available.maxY - size.height, (center.y - size.height / 2).rounded())),
                      width: size.width, height: size.height)
    }

    /// The history runs top down, so up and left are the image before.
    static func step(for keyCode: Int) -> Int? {
        switch keyCode {
        case kVK_LeftArrow, kVK_UpArrow: return -1
        case kVK_RightArrow, kVK_DownArrow: return 1
        default: return nil
        }
    }

    /// Goes to the image before or after this one, and stays at the last one;
    /// false when the window shows no image.
    @discardableResult
    func step(_ offset: Int) -> Bool {
        guard showsImage, let stepper else { return false }
        if stepper.canStep(offset) { stepper.step(offset) }
        return true
    }

    func updateSteps() { imageView?.updateSteps() }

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
    /// only when the user clicks into its text or image.
    func present() {
        window?.makeFirstResponder(nil)
        window?.orderFrontRegardless()
    }

    func windowDidEndLiveResize(_ notification: Notification) { isUserSized = true }

    func windowWillClose(_ notification: Notification) {
        if let window { window.parent?.removeChildWindow(window) }
        onClose()
    }
}

/// Closes on Space, as Quick Look does, when nothing in it takes the key, and
/// on Escape from anywhere in it. Arrows go through the history's images.
private final class ClipboardHistoryDetailPanel: HostPanel {
    var onStep: (Int) -> Bool = { _ in false }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == UInt16(kVK_Space), modifiers.isEmpty || modifiers == .function {
            close()
        } else if event.keyCode == UInt16(kVK_Escape) {
            close()
        } else if modifiers.subtracting([.function, .numericPad]).isEmpty,
                  let offset = ClipboardHistoryDetailWindow.step(for: Int(event.keyCode)), onStep(offset) {
            return
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { close() }
}
