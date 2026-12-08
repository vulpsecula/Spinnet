import AppKit

final class ClipboardHistoryTextDetailContentView: HostView, NSTextViewDelegate {
    private typealias Controls = ClipboardHistoryControls
    private let original: String
    private let dropsOtherFormats: Bool
    private let source: String
    private let restore: (String, Bool) -> Void
    private let save: (String, Bool, @escaping (String?) -> Void) -> Void
    private let scroll = NSTextView.scrollableTextView()
    private let divider = ClipboardHistoryControls.divider()
    private let notice = ClipboardHistoryControls.label(
        localized("Saving keeps only the plain text."), style: ClipboardHistoryControls.callout, lines: nil)
    private let warning = ClipboardHistoryStatusLabel(symbol: "exclamationmark.triangle", color: .systemRed)
    private let editorBackground = HostView()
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
        editor.font = .systemFont(ofSize: 13)
        editor.textContainerInset = .zero
        editor.string = original
        editor.delegate = self
        addSubview(editorBackground)
        for view in [scroll, divider, notice, warning, count, spinner] + buttons { addSubview(view) }
        updateFooter()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 280 - HostStyle.titleBarHeight) }

    override func updateLayerColors() {
        editorBackground.layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
    }

    override func layout() {
        super.layout()
        let y = bounds.height - 18
        let right = Controls.placeTrailing(buttons, edge: bounds.width - 12, centerY: y, spacing: 8)
        let countSize = count.intrinsicContentSize
        let countWidth = max(0, min(countSize.width, right - 12 - (saving ? 24 : 0)))
        Controls.place(count, x: 12, centerY: y, size: NSSize(width: countWidth, height: countSize.height))
        Controls.place(spinner, x: 12 + countWidth + 8, centerY: y, size: NSSize(width: 16, height: 16))
        var footerTop = bounds.height - 36
        if !notice.isHidden || !warning.isHidden {
            let note: NSView = warning.isHidden ? notice : warning
            let noteX: CGFloat = warning.isHidden ? 12 : 13
            let width = max(0, min(note.intrinsicContentSize.width, bounds.width - noteX - 12))
            let height = warning.isHidden ? notice.size(forWidth: width).height : warning.height(at: width)
            footerTop -= 6 + height
            Controls.place(note, x: noteX, centerY: footerTop + 8 + height / 2, size: NSSize(width: width, height: height))
        }
        divider.frame = NSRect(x: 0, y: footerTop - 1, width: bounds.width, height: 1)
        editorBackground.frame = NSRect(x: 0, y: 0, width: bounds.width, height: footerTop - 1)
        scroll.frame = NSRect(x: 8, y: 8, width: max(0, bounds.width - 16), height: max(0, footerTop - 17))
    }

    func textDidChange(_ notification: Notification) { updateFooter() }

    private var isBlank: Bool { editor.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func updateFooter() {
        count.text = localized("\(editor.string.count) characters · \(source)")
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
