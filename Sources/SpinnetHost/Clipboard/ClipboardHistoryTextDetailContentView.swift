import AppKit

final class ClipboardHistoryTextDetailContentView: HostView, NSTextViewDelegate {
    private typealias Controls = ClipboardHistoryControls
    private let original: String
    private let dropsOtherFormats: Bool
    private let source: String
    private let restore: (String, Bool) -> Void
    private let save: (String, Bool, @escaping (String?) -> Void) -> Void
    private let scroll = NSTextView.scrollableTextView()
    private let notice = ClipboardHistoryControls.label(
        localized("Saving keeps only the plain text."), style: ClipboardHistoryControls.callout, lines: nil)
    private let warning = ClipboardHistoryStatusLabel(symbol: "exclamationmark.triangle", color: .systemRed)
    private let editorBackground = HostCard(padding: 0)
    private let count = ClipboardHistoryControls.label(style: HostTextStyle(size: 12, monospacedDigit: true))
    private let spinner = ClipboardHistoryControls.smallProgress()
    private var saving = false
    private var error: String?
    private var editor: NSTextView { scroll.documentView as! NSTextView }
    private lazy var buttons = [
        ClipboardHistoryButton(localized("Copy"), small: true) { [weak self] in self?.restoreText(paste: false) },
        ClipboardHistoryButton(localized("Paste"), small: true, key: "\r") { [weak self] in self?.restoreText(paste: true) },
        ClipboardHistoryButton(localized("Save as New"), small: true, key: "s", modifiers: [.command, .shift]) { [weak self] in
            self?.run(asNew: true)
        },
        ClipboardHistoryButton(localized("Save"), small: true, key: "s") { [weak self] in self?.run(asNew: false) }
    ]

    init(original: String, dropsOtherFormats: Bool, source: String,
         restore: @escaping (String, Bool) -> Void, save: @escaping (String, Bool, @escaping (String?) -> Void) -> Void) {
        self.original = original
        self.dropsOtherFormats = dropsOtherFormats
        self.source = source
        self.restore = restore
        self.save = save
        super.init()
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        editor.drawsBackground = false
        editor.isRichText = false
        editor.importsGraphics = false
        editor.allowsUndo = true
        editor.font = .systemFont(ofSize: HostStyle.Settings.Font.cta.size)
        // The text sits 8 in from the surface (the line fragment adds 5).
        editor.textContainerInset = NSSize(width: 8 - (editor.textContainer?.lineFragmentPadding ?? 5), height: 8)
        editor.string = original
        editor.delegate = self
        editor.setAccessibilityLabel(localized("Text"))
        addSubview(editorBackground)
        // A surface 8 in from the panel: radius 14 (DESIGN.md, Shapes).
        editorBackground.layer?.cornerRadius = HostStyle.panelSurfaceRadius
        editorBackground.contentView.addSubview(scroll)
        for view in [notice, warning, count, spinner] + buttons { addSubview(view) }
        buttons.last?.isPrimary = true
        updateFooter()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 280 - HostStyle.titleBarHeight) }

    override func layout() {
        super.layout()
        let inset = HostStyle.panelContentInset
        let footer = bounds.height - 30
        _ = Controls.placeTrailing(buttons, edge: bounds.width - inset, centerY: footer, spacing: 8)
        let editorHeight = max(0, bounds.height - 126)
        editorBackground.frame = NSRect(x: HostStyle.panelSurfaceInset, y: 0,
                                        width: max(0, bounds.width - 2 * HostStyle.panelSurfaceInset), height: editorHeight)
        scroll.frame = NSRect(origin: .zero, size: editorBackground.frame.size)
        // The note line sits 12 under the surface.
        let lineY = editorHeight + 12 + 8
        let available = max(0, bounds.width - 2 * inset)
        let countSize = count.intrinsicContentSize
        let countWidth = min(countSize.width, available * 0.52)
        let countX = bounds.width - inset - countWidth
        Controls.place(count, x: countX, centerY: lineY, size: NSSize(width: countWidth, height: countSize.height))
        Controls.place(spinner, x: countX - 24, centerY: lineY, size: NSSize(width: 16, height: 16))
        let note = warning.isHidden ? notice : warning
        let noteWidth = max(0, min(note.intrinsicContentSize.width, countX - inset - (saving ? 36 : 16)))
        Controls.place(note, x: inset, centerY: lineY, size: NSSize(width: noteWidth, height: note.intrinsicContentSize.height))
    }

    func textDidChange(_ notification: Notification) { updateFooter() }

    private var isBlank: Bool { editor.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func updateFooter() {
        count.text = localized("\(editor.string.count) characters, \(source)")
        notice.isHidden = error != nil || !dropsOtherFormats
        warning.text = error ?? ""
        warning.isHidden = error == nil
        spinner.isHidden = !saving
        buttons[0].isEnabled = !isBlank
        buttons[1].isEnabled = !isBlank
        buttons[2].isEnabled = !isBlank && !saving
        buttons[3].isEnabled = !isBlank && !saving && editor.string != original
        needsLayout = true
    }

    private func restoreText(paste: Bool) {
        guard !isBlank else { return }
        restore(editor.string, paste)
    }

    private func run(asNew: Bool) {
        guard !isBlank, !saving, asNew || editor.string != original else { return }
        saving = true
        error = nil
        updateFooter()
        save(editor.string, asNew) { [weak self] failure in
            guard let self else { return }
            self.saving = false
            self.error = failure
            self.updateFooter()
        }
    }
}
