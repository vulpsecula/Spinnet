import AppKit
import SpinnetWindowing
import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

/// Regressions found comparing the Plugin UI canvas's boards with the Host's
/// on-screen drawing (Tests/Fixtures/PluginUIBoards holds the boards'
/// example pages and views).
@MainActor
final class PluginUIBoardTests: XCTestCase {
    // MARK: - List and Grid

    func testListRowsTakeTheirOwnHeights() throws {
        let model = try openPage("list-single")
        let collection = try XCTUnwrap(model.collection)
        XCTAssertTrue(PageCollectionMetrics.hasRowsOfTheirOwnHeight(collection))
        let items = collection.items
        XCTAssertEqual(PageCollectionMetrics.listRowHeight(of: items[0]), 48, "a row with a subtitle")
        XCTAssertEqual(PageCollectionMetrics.listRowHeight(of: items[3]), 36, "a one-line row")
        // Three rows with subtitles, three without, and a seventh position
        // with no item, under one header row and inside the card's padding.
        let expected: CGFloat = 3 * 48 + 4 * 36 + PageCollectionMetrics.headerHeight + 2 * PluginUIStyle.List.cardPadding
        XCTAssertEqual(PageCollectionMetrics.height(of: collection), expected)
    }

    func testSearchFieldFocusShowsTheSelectionInTheAccent() throws {
        let model = try openPage("list-single")
        model.didFocus("query")
        XCTAssertTrue(model.collectionIsFocused, "The List board: Up, Down and Return act on the selection from the search field")
        model.didFocus("plugins")
        XCTAssertTrue(model.collectionIsFocused)
    }

    // MARK: - Fields

    func testPageFieldsShowTheirTitles() throws {
        let fields = try pageView("fields-text")
        let titled = descendants(fields.view).compactMap { $0 as? PageTitledFieldView }
        XCTAssertEqual(titled.map { $0.title.isHidden ? nil : $0.title.text }, ["Name", "Search", "Message"])
        let name = try XCTUnwrap(titled.first)
        XCTAssertEqual(name.field.frame.minY - name.title.frame.maxY, PluginUIStyle.fieldLabelGap, accuracy: 0.5)
        XCTAssertEqual(name.title.textColor, PluginUIStyle.fieldLabel)

        let choice = try pageView("fields-choice-toggle")
        let popUp = try XCTUnwrap(descendants(choice.view).compactMap { $0 as? PagePopUpButton }.first)
        let holder = try XCTUnwrap(popUp.superview as? PageTitledFieldView)
        XCTAssertEqual(holder.title.text, "Language")
        XCTAssertEqual(popUp.alignmentRect(forFrame: popUp.frame).width, holder.bounds.width, accuracy: 0.5,
                       "The Fields board: a choice field is as wide as the page")
    }

    /// Titles moved above their fields, and rows centred a button on the
    /// title and field together, so Homebrew's Refresh sat above its pop-up.
    func testARowAlignsItsControlsOnOneLineBelowTheTitles() throws {
        for name in ["homebrew-installed", "homebrew-outdated", "homebrew-taps"] {
            let page = try pageView(name)
            let rows = descendants(page.view).compactMap { $0 as? PageComponentStackView }
            XCTAssertFalse(rows.isEmpty)
            for row in rows {
                let controls = row.subviews.compactMap { child -> NSRect? in
                    let inside = descendants(child)
                    if let popUp = inside.compactMap({ $0 as? PagePopUpButton }).first {
                        return row.convert(popUp.alignmentRect(forFrame: popUp.bounds), from: popUp)
                    }
                    let control = inside.first { $0 is PageFieldBoxComponentView } ?? inside.first { $0 is NSButton }
                    return control.map { row.convert($0.bounds, from: $0) }
                }
                XCTAssertEqual(controls.count, row.subviews.count, name)
                for control in controls {
                    XCTAssertEqual(control.midY, controls[0].midY, accuracy: 0.5, name)
                    XCTAssertEqual(control.height, PluginUIStyle.fieldHeight, accuracy: 0.5, name)
                }
            }
        }
    }

    func testStatusTextIsReadableOnItsTintedBoxInLight() throws {
        func luminance(_ color: NSColor) throws -> CGFloat {
            let color = try XCTUnwrap(color.usingColorSpace(.sRGB))
            let parts = [color.redComponent, color.greenComponent, color.blueComponent]
                .map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
        let panel = HostStyle.rgb(0xF4F6FA)
        for accent in PluginViewAccent.allCases {
            let text = HostStyle.rgb(try XCTUnwrap(PluginViewAccent.lightStatusShades[accent]))
            var tint = NSColor.clear
            NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance { tint = accent.nsColor.usingColorSpace(.sRGB) ?? .clear }
            let box = try XCTUnwrap(panel.blended(withFraction: 0.13, of: tint))
            XCTAssertGreaterThanOrEqual((try luminance(box) + 0.05) / (try luminance(text) + 0.05), 4.5, accent.rawValue)
        }
    }

    func testInlineCodeSitsOnTheCodeFill() throws {
        let view = PluginMarkdownTextView(blocks: [.paragraph([.text("Run ", []), .text("brew", .code), .text(" now", [])])])
        view.frame.size = NSSize(width: 300, height: 40)
        host(view)
        let paragraph = try XCTUnwrap(descendants(view).compactMap { $0 as? MarkdownParagraph }.first)
        let fill = try XCTUnwrap(paragraph.codeFills.first)
        XCTAssertEqual(paragraph.codeFills.count, 1)
        XCTAssertEqual(fill.cornerRadius, 4)
        XCTAssertGreaterThan(fill.frame.minX, 0)
        XCTAssertNotNil(fill.backgroundColor)
    }

    /// The fill was placed by a second layout of the same text, and slid off
    /// the code when the label's line spacing changed (2026-12-25).
    func testInlineCodeOnALaterLineSitsOnItsOwnLine() throws {
        let view = PluginMarkdownTextView(blocks: [.paragraph([.text("Run\n\n", []), .text("brew", .code)])])
        view.frame.size = NSSize(width: 300, height: 80)
        host(view)
        let paragraph = try XCTUnwrap(descendants(view).compactMap { $0 as? MarkdownParagraph }.first)
        let fill = try XCTUnwrap(paragraph.codeFills.first)
        XCTAssertEqual(fill.frame.maxY, paragraph.bounds.maxY, accuracy: 1)
        XCTAssertEqual(paragraph.bounds.maxY - fill.frame.minY, 15, accuracy: 1.5)
    }

    func testAPathFieldShowsTheShortenedPathAtRest() {
        let folder = ResourcePathFieldView(kind: .folder, value: NSHomeDirectory() + "/Documents", onChange: { _ in })
        XCTAssertEqual(folder.field.display?.text, "~/Documents")
        folder.updateValue("")
        XCTAssertNil(folder.field.display)
    }

    func testAPathFieldWithAValueIsNotFocusedWhenItsWindowOpens() {
        for (value, focused) in [("/System/Applications", false), ("", true)] {
            let view = ResourcePathFieldView(kind: .folder, value: value, onChange: { _ in })
            host(view)
            let window = view.window
            window?.setFrameOrigin(NSPoint(x: -6000, y: -6000))
            window?.orderBack(nil)
            XCTAssertEqual(view.field.currentEditor() != nil, focused, "value: \(value)")
            window?.makeFirstResponder(view.field)
            XCTAssertNotNil(view.field.currentEditor(), "a click or Tab still edits it")
            window?.orderOut(nil)
        }
    }

    func testAListHeaderIsFilledOnlyWhileRowsScrollUnderIt() throws {
        let page = try pageView("homebrew-installed")
        let list = try XCTUnwrap(descendants(page.view).compactMap { $0 as? PageCollectionScrollView }.first)
        list.frame.size.height = 100
        list.layoutSubtreeIfNeeded()
        list.collectionView.layoutSubtreeIfNeeded()
        func header() -> PageSectionHeader? { descendants(list).compactMap { $0 as? PageSectionHeader }.first }
        XCTAssertEqual(header()?.isPinnedOverRows, false, "a second fill over the card shows as a band in Dark")
        list.contentView.scroll(to: NSPoint(x: 0, y: 40))
        list.reflectScrolledClipView(list.contentView)
        list.collectionView.layoutSubtreeIfNeeded()
        XCTAssertEqual(header()?.isPinnedOverRows, true)
    }

    func testMultilineTextSitsTenInAndTheBoxKeepsItsMinimumWithTheStatus() throws {
        let page = try pageView("dark-fields")
        let box = try XCTUnwrap(descendants(page.view).compactMap { $0 as? PageFieldBoxComponentView }
            .first { descendants($0).contains { $0 is PageNSTextView } })
        let text = try XCTUnwrap(descendants(box).compactMap { $0 as? PageNSTextView }.first)
        let scroll = try XCTUnwrap(text.enclosingScrollView)
        let glyphX = scroll.frame.minX + text.textContainerOrigin.x + (text.textContainer?.lineFragmentPadding ?? 0)
        XCTAssertEqual(glyphX, 10, accuracy: 0.5)
        let glyphY = scroll.frame.minY + text.textContainerOrigin.y
        XCTAssertEqual(glyphY, PluginUIStyle.fieldVerticalInset, accuracy: 0.5)
        XCTAssertEqual(box.bounds.height, PageMultilineTextField.minimumHeight, accuracy: 0.5,
                       "The status line sits inside the 64-point minimum, as on the Pages-Dark board")
    }

    func testFormMultilineIsDrawnInTheFieldBox() throws {
        let view = try viewController("view-whole")
        let editor = try XCTUnwrap(descendants(view.view).compactMap { $0 as? ConfigurationTextEditorView }.first)
        let box = try XCTUnwrap(editor.fieldBox)
        XCTAssertEqual(box.frame, editor.bounds)
        XCTAssertGreaterThanOrEqual(editor.bounds.height, PageMultilineTextField.minimumHeight)
        XCTAssertNil(editor.layer?.backgroundColor, "no bordered text area under the box")
        _ = view.view.window?.makeFirstResponder(editor.textView)
        XCTAssertTrue(box.focused)
        XCTAssertFalse(box.showsRing, "the view's only field")
    }

    /// DESIGN.md, Fields: the ring tells several fields apart, so a search
    /// field and a view's only field show just the caret.
    func testOnlyOneOfSeveralFieldsIsRinged() throws {
        func box(_ page: (view: NSView, model: PluginPageModel), focusing id: String, at index: Int = 0) throws -> PluginFieldBoxView {
            page.model.didFocus(id)
            page.view.layoutSubtreeIfNeeded()
            let boxes = descendants(page.view).compactMap { $0 as? PageFieldBoxComponentView }
            let box = try XCTUnwrap(boxes.first { $0.box.focused }).box
            XCTAssertEqual(boxes.filter(\.box.focused).count, 1, id)
            return box
        }
        XCTAssertFalse(try box(pageView("list-single"), focusing: "query").showsRing, "a search field")
        let several = try pageView("fields-text")
        let name = try XCTUnwrap(several.model.page.components.compactMap { component -> String? in
            if case .textField(let field) = component { return field.id }
            return nil
        }.first)
        XCTAssertTrue(try box(several, focusing: name).showsRing)

        let harness = try PluginViewHarness()
        harnesses.append(harness)
        try harness.present(.object(["title": .string("Lookup"), "form": .object([
            "fields": .array(["query", "notes"].map {
                .object(["key": .string($0), "kind": .string($0 == "notes" ? "multiline_text" : "text"), "title": .string($0)])
            })
        ])]))
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        let form = PluginViewViewController(model: model, fill: PluginPanelFill())
        host(form.view)
        let line = try XCTUnwrap(descendants(form.view).compactMap { $0 as? PluginViewTextFieldBoxView }.first)
        let area = try XCTUnwrap(descendants(form.view).compactMap { $0 as? ConfigurationTextEditorView }.first)
        XCTAssertTrue(form.view.window?.makeFirstResponder(line.textField) == true)
        XCTAssertTrue(line.box.showsRing)
        XCTAssertTrue(form.view.window?.makeFirstResponder(area.textView) == true)
        XCTAssertEqual(area.fieldBox?.showsRing, true)
        XCTAssertFalse(line.box.showsRing)
    }

    func testAFieldTakesTheHostsFill() throws {
        for (name, dark) in [(NSAppearance.Name.aqua, false), (.darkAqua, true)] {
            var alpha: CGFloat = 0
            NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
                alpha = PluginUIStyle.quietFill(dark: dark).cgColor.alpha
            }
            XCTAssertEqual(alpha, HostStyle.increaseContrast ? (dark ? 0.16 : 0.12) : 0.05, accuracy: 0.001)
        }
    }

    func testSettingControlsPutTitlesAboveAndTheSwapBetweenEqualPopUps() throws {
        let view = try viewController("fields-setting-controls")
        let pickers = descendants(view.view).compactMap { $0 as? PluginViewSettingPickerView }
        XCTAssertEqual(pickers.count, 2)
        let (from, into) = (pickers[0], pickers[1])
        XCTAssertEqual(from.frame.minY, into.frame.minY, "a swapping pair shares a line")
        XCTAssertEqual(from.frame.width, into.frame.width, accuracy: 0.5)
        XCTAssertLessThan(from.label.frame.maxY, from.popUp.alignmentRect(forFrame: from.popUp.frame).minY)
        XCTAssertEqual(from.label.textColor, PluginUIStyle.fieldLabel)
        let swap = try XCTUnwrap(descendants(view.view).compactMap { $0 as? PluginViewSymbolButton }
            .first { $0.glyph != nil })
        XCTAssertEqual(swap.frame.size, NSSize(width: 28, height: 28))
        let swapFrame = swap.convert(swap.bounds, to: from.superview)
        XCTAssertEqual(swapFrame.minX - from.frame.maxX, 8, accuracy: 0.5)
        XCTAssertEqual(into.frame.minX - swapFrame.maxX, 8, accuracy: 0.5)
        let popUpFrame = from.convert(from.popUp.alignmentRect(forFrame: from.popUp.frame), to: from.superview)
        XCTAssertEqual(swapFrame.midY, popUpFrame.midY, accuracy: 1)
    }

    func testNamedColoursUseTheFoundationsShades() throws {
        let green = try XCTUnwrap(PluginUIStyle.namedColor(.green))
        func resolved(_ color: NSColor, _ name: NSAppearance.Name) -> NSColor {
            var result = color
            NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
                result = color.usingColorSpace(.sRGB) ?? color
            }
            return result
        }
        XCTAssertEqual(resolved(green, .aqua).hexRGB, 0x1E8E4A)
        XCTAssertEqual(resolved(green, .darkAqua).hexRGB, 0x4ADE80)
        XCTAssertEqual(resolved(PluginViewAccent.green.nsColor, .aqua).hexRGB, 0x1E8E4A, "field accents share the shades")
        XCTAssertEqual(resolved(PluginPageColor.named(.yellow).nsColor, .aqua).hexRGB, 0xA67800)
        XCTAssertNil(PluginUIStyle.namedColor(.secondary), "the label colours stay the system's")
        let contrast = try XCTUnwrap(PluginUIStyle.namedColor(.green, increaseContrast: { true }))
        XCTAssertEqual(resolved(contrast, .aqua).hexRGB, resolved(.systemGreen, .aqua).hexRGB,
                       "Increase Contrast takes the system colour, which resolves to its high-contrast shade")
    }

    // MARK: - Text

    func testATextTitleSitsAboveItsMarkdown() throws {
        let page = try pageView("text-markdown")
        let text = try XCTUnwrap(descendants(page.view).compactMap { $0 as? PageTextComponentView }.first)
        let body = try XCTUnwrap(descendants(text).compactMap { $0 as? PluginMarkdownTextView }.first)
        XCTAssertFalse(text.heading.isHidden)
        XCTAssertEqual(body.frame.minY - text.heading.frame.maxY, 4, accuracy: 0.5)
    }

    func testCommandOutputFillIsDrawnByAClipViewThatIsNotOpaque() {
        let scroll = PluginCommandOutputView.makeOutputView()
        XCTAssertTrue(scroll.contentView is OutputClipView)
        XCTAssertFalse(scroll.contentView.isOpaque, "an opaque clip view composites the translucent fill onto black")
        XCTAssertTrue(scroll.drawsBackground)
        XCTAssertEqual(scroll.backgroundColor, PluginUIStyle.codeFill)
        let text = scroll.documentView as? NSTextView
        XCTAssertEqual(text?.textContainer?.lineFragmentPadding, 0, "the text sits 8 inside the fill")
    }

    // MARK: - Detail and Actions

    func testDetailSectionsFollowTheDetailBoard() throws {
        let view = try viewController("detail-sections")
        let sections = descendants(view.view).compactMap { $0 as? PluginViewDetailSectionView }
        XCTAssertEqual(sections.count, 4)
        let greeting = sections[0]
        XCTAssertEqual(greeting.titleLabel.textColor, PluginUIStyle.fieldLabel)
        let copy = try XCTUnwrap(greeting.copyButton)
        XCTAssertNotNil(copy.glyph, "a round Lucide button")
        XCTAssertEqual(copy.frame.size, NSSize(width: 24, height: 24))
        XCTAssertEqual(copy.layer?.cornerRadius, 12)
        // The code block's fill reaches the card's edge; its code stays on the lane.
        let code = try XCTUnwrap(descendants(greeting).compactMap { $0 as? MarkdownCodeBlock }.first)
        XCTAssertEqual(code.fill.frame.minX, -PluginViewDetailSectionView.sideInset)
        XCTAssertEqual(code.fill.cornerRadius, PluginUIStyle.surfaceRadius)
        // Loading is a skeleton, not a spinner.
        let loading = try XCTUnwrap(sections[1].bodyView as? PluginViewLoadingView)
        XCTAssertEqual(loading.lines.count, 2)
        XCTAssertTrue(descendants(sections[1]).compactMap { $0 as? NSProgressIndicator }.isEmpty)
        // A failure is a red box from edge to edge.
        let failure = try XCTUnwrap(sections[3].bodyView as? PluginViewFailureBox)
        XCTAssertEqual(failure.frame.minX, 0)
        XCTAssertEqual(failure.frame.width, sections[3].bounds.width)
        XCTAssertEqual(failure.accessibilityValue() as? String, "The DeepL quota is used up")
    }

    func testActionLabelPartsSitFourApart() {
        XCTAssertEqual(PluginActionButton.labelSpacing, 4)
    }

    // MARK: - Controls

    /// Buttons and pop-ups are Settings' own: 28 high on glass of radius 10,
    /// not the system's grey capsule.
    func testButtonsAndPopUpsLieOnTheHostsGlass() throws {
        let progress = try XCTUnwrap(descendants(pageView("progress-bars").view).compactMap { $0 as? PageProgressComponentView }.first)
        let form = try viewController("view-whole").view
        var controls: [NSButton] = [progress.cancel]
        controls += descendants(form).compactMap { $0 as? PluginActionButton }
        controls += descendants(form).compactMap { $0 as? PluginPopUpButton }
        controls += descendants(try pageView("fields-choice-toggle").view).compactMap { $0 as? PagePopUpButton }
        XCTAssertTrue(controls.contains { $0 is PagePopUpButton } && controls.contains { $0 is PluginViewPopUpButton })
        for control in controls {
            let glass = try XCTUnwrap(control.subviews.compactMap { $0 as? HostControlGlass }.first)
            XCTAssertFalse(control.isBordered)
            XCTAssertEqual(glass.cornerRadius, HostStyle.Settings.Radius.sm)
            XCTAssertEqual(control.intrinsicContentSize.height, 28)
            XCTAssertEqual(control.alignmentRect(forFrame: control.frame), control.frame)
        }
    }

    /// White glass on a white panel left buttons as bare words in Light.
    func testAGlassControlHasAnEdgeInLight() throws {
        let glass = HostControlGlass()
        glass.frame.size = NSSize(width: 80, height: 28)
        host(glass)
        XCTAssertFalse(glass.clipsToBounds, "its shadow falls outside it")
        for (name, shows) in [(NSAppearance.Name.aqua, true), (.darkAqua, false)] {
            glass.appearance = NSAppearance(named: name)
            glass.refreshLayerColors()
            XCTAssertGreaterThan(glass.edge.borderWidth, 0)
            XCTAssertEqual(try XCTUnwrap(glass.cast.shadowColor).alpha > 0.05, shows, name.rawValue)
            guard !HostStyle.increaseContrast else { continue }
            XCTAssertEqual(try XCTUnwrap(glass.edge.borderColor).alpha > 0.1, shows, name.rawValue)
        }
    }

    func testAPopUpShowsItsChoiceAndKeepsItsWidth() throws {
        var chosen: [Int] = []
        let popUp = PluginViewPopUpButton(spokenTitle: "Into", titles: ["English", "Chinese, Simplified"]) { chosen.append($0) }
        popUp.selectItem(at: 0)
        popUp.frame.size = popUp.intrinsicContentSize
        host(popUp)
        XCTAssertEqual(popUp.shownTitle.text, "English")
        let width = popUp.intrinsicContentSize.width
        popUp.selectItem(at: 1)
        popUp.viewWillDraw()
        XCTAssertEqual(popUp.shownTitle.text, "Chinese, Simplified")
        XCTAssertEqual(popUp.intrinsicContentSize.width, width)
        popUp.menu?.performActionForItem(at: 0)
        popUp.viewWillDraw()
        XCTAssertEqual(popUp.shownTitle.text, "English")
        XCTAssertEqual(chosen, [0])
    }

    func testProgressTakesTheHostsStatusColours() {
        XCTAssertEqual(PluginUIStyle.Progress.done, .systemGreen)
        XCTAssertEqual(PluginUIStyle.Progress.failed, .systemRed)
        XCTAssertEqual(PluginUIStyle.Progress.cancelled, .tertiaryLabelColor)
    }

    // MARK: - Plugin Settings and Configuration Sheets

    func testSheetTextFieldsAreQuietFillBoxes() {
        let field = ConfigurationTextFieldView(text: "https://api-free.deepl.com", placeholder: "", onChange: { _ in })
        XCTAssertTrue(field.cell is ConfigurationFieldBoxCell)
        XCTAssertFalse(field.isBezeled, "The Fields boards draw no border")
        XCTAssertFalse(field.drawsBackground)
        XCTAssertEqual(field.intrinsicContentSize.height, PluginUIStyle.fieldHeight)
        let cell = field.cell as! ConfigurationFieldBoxCell
        let box = NSRect(x: 0, y: 0, width: 300, height: 28)
        // The cell sets its glyphs 2 inside its drawing rect (the line
        // fragment padding), so they start 10 in.
        XCTAssertEqual(cell.drawingRect(forBounds: box).minX + 2, ConfigurationFieldBox.textInset, accuracy: 0.5)
        XCTAssertEqual(cell.focusRingMaskBounds(forFrame: box, in: field), box)
    }

    func testPluginSettingsFollowTheBoard() throws {
        let page = try settingsPage()
        let views = descendants(page)
        // The credential's Show sits inside its box.
        let credential = try XCTUnwrap(views.compactMap { $0 as? CredentialFieldView }.first)
        let secure = try XCTUnwrap(descendants(credential).compactMap { $0 as? NSSecureTextField }.first)
        XCTAssertTrue(secure.cell is ConfigurationSecureFieldBoxCell)
        XCTAssertEqual(secure.frame.width, credential.bounds.width)
        let reveal = try XCTUnwrap(descendants(credential).compactMap { $0 as? PluginSheetButton }.first)
        XCTAssertLessThan(reveal.frame.maxX, secure.frame.maxX)
        XCTAssertEqual((secure.cell as? ConfigurationSecureFieldBoxCell)?.trailingInset, CredentialFieldView.revealRoom)
        // A key that is still needed says for what, in its own field.
        XCTAssertEqual(credential.hint, "Needed to use DeepL")
        // A choice's fields start in one column, its names in another.
        let translator = try settingsPage(TestRepository.root.appendingPathComponent("Tests/Fixtures/HostPlugins/Translator.spinnetplugin"))
        let nested = descendants(translator).compactMap { $0 as? PluginSettingRowView }.filter { $0.superview is SettingsReorderBlock }
        XCTAssertFalse(nested.isEmpty)
        for row in nested {
            let editor = try XCTUnwrap(row.subviews.first { !($0 is HostLabel) && !($0 is HostCapsuleButton) })
            XCTAssertEqual(editor.frame.minX, 44 + 104 + 12, row.key)
        }
    }

    func testAMissingResourceIsOneOrangeBoxWithChooseAgain() {
        let gone = NSTemporaryDirectory() + "SpinnetBoard-\(UUID().uuidString)/Exports"
        let view = ResourcePathFieldView(kind: .folder, value: gone, onChange: { _ in })
        XCTAssertTrue(view.isShowingMissing)
        let label = descendants(view.missingBox).compactMap { $0 as? PluginSheetSymbolLabel }.first
        XCTAssertEqual(label?.accessibilityValue() as? String, "“Exports” is no longer there. Choose a replacement.")
        XCTAssertTrue(descendants(view).compactMap { $0 as? ConfigurationTextFieldView }.allSatisfy(\.isHidden))
        view.updateValue(NSTemporaryDirectory())
        XCTAssertFalse(view.isShowingMissing)
    }

    // MARK: - Icons

    func testADrawnTemplateIconWeighsTheSameAsTheSymbolsBesideIt() {
        let homebrew = MenuItemIcon(picture: MenuItemIcon.Picture(url: URL(fileURLWithPath: "/mug.pdf"), darkURL: nil, isTemplate: true))
        let tile = MenuItemIcon(picture: MenuItemIcon.Picture(url: URL(fileURLWithPath: "/app.png"), darkURL: nil, isTemplate: false))
        // The Library's well: 28 points, symbols at 17.
        let drawn = MenuItemIconImageView(icon: homebrew, side: 28, symbolPointSize: 17)
        XCTAssertEqual(drawn.pictureSide, 17 * (32.0 / 38) / 0.72, accuracy: 0.01,
                       "the Menu's proportions: a template picture 32 of 38 where a symbol is 72%")
        XCTAssertLessThan(drawn.pictureSide, 28)
        XCTAssertEqual(MenuItemIconImageView(icon: tile, side: 28, symbolPointSize: 17).pictureSide, 28,
                       "a full-colour App icon is its own tile")
    }

    // MARK: - Helpers

    private var harnesses: [AnyObject] = []
    private var windows: [NSWindow] = []

    override func tearDown() {
        for window in windows { window.close() }
        windows.removeAll()
        harnesses.removeAll()
        super.tearDown()
    }

    private static var fixtures: URL {
        TestRepository.root.appendingPathComponent("Tests/Fixtures/PluginUIBoards", isDirectory: true)
    }

    private func example(_ name: String, in file: String) throws -> JSONValue {
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: Self.fixtures.appendingPathComponent(file)))
        guard case .object(let examples) = value else { throw CocoaError(.fileReadCorruptFile) }
        return try XCTUnwrap(examples[name])
    }

    private func openPage(_ name: String) throws -> PluginPageModel {
        let harness = try PageHarness()
        harnesses.append(harness)
        try harness.open(example(name, in: "pages.json"))
        return try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
    }

    private func pageView(_ name: String) throws -> (view: NSView, model: PluginPageModel) {
        let model = try openPage(name)
        let page = PluginPageView(model: model, fill: PluginPanelFill())
        host(page)
        return (page, model)
    }

    private func viewController(_ name: String) throws -> PluginViewViewController {
        let harness = try PluginViewHarness(fixture: Self.fixtures.appendingPathComponent("Translator.spinnetplugin"))
        harnesses.append(harness)
        harness.stored = ["from": .string("auto"), "into": .string("de"), "show_original": .bool(true)]
        harness.provider.states = [
            "deepl-delivered": .delivered("Guten Morgen, alle zusammen."),
            "deepl-failed": .failed("The DeepL quota is used up")
        ]
        try harness.present(example(name, in: "views.json"))
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        let controller = PluginViewViewController(model: model, fill: PluginPanelFill())
        host(controller.view)
        return controller
    }

    private func settingsPage(_ package: URL? = nil) throws -> PluginSettingsPageView {
        let package = package ?? Self.fixtures.appendingPathComponent("TranslatorSettings.spinnetplugin", isDirectory: true)
        let manifest = try PluginManifestLoader.load(packageAt: package).manifest
        let grants = PluginCapabilityGrantStore()
        let store = try PluginSettingsStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinnetBoard-\(UUID().uuidString).json"))
        let model = PluginSettingsModel(
            manifest: manifest, store: store, credentialStore: InMemoryPluginCredentialStore(),
            approveConsent: { _, _ in },
            consent: { HTTPSEndpointConsent(manifest: manifest, settings: $0, grantStore: grants) },
            onSaved: {}
        )
        let page = PluginSettingsPageView(model: model)
        page.frame.size = NSSize(width: 560, height: 800)
        host(page)
        return page
    }

    private func host(_ view: NSView) {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: PluginViewPanelWindow.width, height: 900),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        windows.append(window)
        view.layoutSubtreeIfNeeded()
        view.layoutSubtreeIfNeeded()
    }

    private func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
}

private extension NSColor {
    var hexRGB: UInt32? {
        guard let color = usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> UInt32 { UInt32((value * 255).rounded()) }
        return byte(color.redComponent) << 16 | byte(color.greenComponent) << 8 | byte(color.blueComponent)
    }
}
