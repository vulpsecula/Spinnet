import AppKit
import SpinnetCore
import SwiftUI

/// Draws one Plugin View from its description: the title, the Plugin's
/// setting controls, a Form, a Detail and Actions, in that order, with an
/// inline error and repair route, a busy state, and a toast. Every component
/// carries the accessibility label `PluginViewModel.accessibilityLabels`
/// lists.
struct PluginViewContent: View {
    @ObservedObject var model: PluginViewModel
    @FocusState private var focusedField: String?
    @State private var detailHeight: CGFloat = 0
    @Environment(\.pluginPanelFills) private var fills

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 12) {
                if let progress = model.operationProgress {
                    Text(progress).font(SwiftUIHostStyle.Font.secondary).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !model.description.settings.isEmpty {
                    settingsRow
                }
                if let error = model.error {
                    errorBox(error)
                }
                if let form = model.description.form {
                    formView(form)
                }
                if let detail = model.description.detail {
                    detailView(detail)
                }
                if !model.description.actions.isEmpty {
                    actionsRow
                }
            }
            // 14 inside, not the canvas's 16: the published page width for
            // items (`PageSizing.defaultItemsWidth`, 412) is 440 less 28.
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 14)
            if let line = model.insertionTargetLine {
                PluginFrameTargetLine(line: line)
            }
        }
        .frame(minWidth: PluginViewPanelWindow.width, maxWidth: fills ? .infinity : PluginViewPanelWindow.width,
               maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        .overlay(alignment: .bottom) { PluginFrameToast(text: model.toast) }
        .animation(HostMotion.settle.animation, value: model.toast)
        // A link in Detail text opens under the `open_url` rules.
        .environment(\.openURL, OpenURLAction { url in
            model.open(url)
            return .handled
        })
        .onAppear {
            focusedField = model.description.form?.fields.first { $0.kind != .toggle && $0.kind != .choice }?.key
        }
        .onChange(of: model.toast) { toast in
            guard let toast else { return }
            Self.announce(toast)
        }
        // A refused or failed insertion is announced as well as shown, so a
        // VoiceOver user hears that nothing was inserted (P6).
        .onChange(of: model.error?.message) { message in
            guard model.showsInsertionTargets, let message else { return }
            Self.announce(message)
        }
    }

    private static func announce(_ text: String) {
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }

    // MARK: - Header

    private var header: some View {
        PluginFrameTitleBar(
            title: model.title, subtitle: model.description.subtitle, isPinned: model.isPinned,
            togglePin: { model.isPinned.toggle() }, close: { model.close() },
            isBusy: model.isBusy,
            operationBusy: model.isPerformingOperation ? (model.operationProgress ?? PluginViewModel.operationBusyLabel) : nil
        )
    }

    // MARK: - Setting controls

    private var settingsRow: some View {
        PluginViewFlowLayout(spacing: 10) {
            ForEach(model.description.settings, id: \.key) { control in
                switch control.kind {
                case .toggle:
                    Toggle(control.title, isOn: Binding(
                        get: { model.settingValue(control) == .bool(true) },
                        set: { model.changeSetting(control, to: .bool($0)) }
                    ))
                    .toggleStyle(.checkbox)
                    .accessibilityLabel(control.title)
                default:
                    Picker(control.title, selection: Binding(
                        get: { if case .string(let value) = model.settingValue(control) { return value } else { return "" } },
                        set: { model.changeSetting(control, to: .string($0)) }
                    )) {
                        ForEach(control.choices, id: \.value) { Text($0.title).tag($0.value) }
                    }
                    .pickerStyle(.menu)
                    .fixedSize()
                    .accessibilityLabel(control.title)
                }
                if let other = model.swapTarget(of: control) {
                    let label = PluginViewModel.swapLabel(control, with: other)
                    Button { model.swapSettings(control) } label: { Image(systemName: "arrow.left.arrow.right") }
                        .buttonStyle(.borderless)
                        .help(label)
                        .accessibilityLabel(label)
                }
            }
        }
        .font(.caption)
        .controlSize(.small)
    }

    // MARK: - Error

    private func errorBox(_ error: ActionFailure) -> some View {
        PluginFrameErrorBanner(message: error.message, guidance: model.repairRoute?.guidance,
                               repairTitle: model.repairRoute?.title, repair: { model.repair() })
    }

    // MARK: - Form

    private func formView(_ form: PluginViewForm) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(form.fields, id: \.key) { field in
                VStack(alignment: .leading, spacing: 3) {
                    if field.kind != .toggle {
                        Text(field.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    editor(for: field)
                }
            }
            if form.submitsOnReturn {
                // No button to see, but Command-Return still submits.
                Button("") { model.submit() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
            } else {
                HStack {
                    Spacer()
                    Button(form.submitTitle) { model.submit() }
                        .pluginActionButton(prominent: true)
                        .keyboardShortcut(.return, modifiers: .command)
                        .help("\(form.submitTitle) (⌘↩)")
                        .accessibilityLabel(form.submitTitle)
                }
            }
        }
    }

    @ViewBuilder
    private func editor(for field: PluginViewField) -> some View {
        let key = field.key
        switch field.kind {
        case .toggle:
            Toggle(field.title, isOn: Binding(
                get: { model.values[key] == .bool(true) },
                set: { model.edit(key, to: .bool($0)) }
            ))
            .toggleStyle(.checkbox)
            .accessibilityLabel(field.title)
        case .choice:
            Picker(field.title, selection: Binding(
                get: { model.text(of: key) },
                set: { model.edit(key, to: .string($0)) }
            )) {
                ForEach(field.choices, id: \.value) { Text($0.title).tag($0.value) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .accessibilityLabel(field.title)
        case .multilineText:
            ConfigurationTextEditor(text: text(key), placeholder: field.placeholder ?? "", tabMovesFocus: true,
                                    onReturn: model.description.form?.submitsOnReturn == true ? { model.submit() } : nil)
                .focused($focusedField, equals: key)
                .accessibilityLabel(field.title)
        default:
            // Always the same field in a box the Host draws, so a change of
            // accent while the user types only recolours the box and never
            // replaces the field, its focus or its caret.
            VStack(alignment: .leading, spacing: 3) {
                TextField(field.placeholder ?? "", text: text(key))
                    .textFieldStyle(.plain)
                    .focused($focusedField, equals: key)
                    .onSubmit { model.submit() }
                    .accessibilityLabel(field.title)
                    .accessibilityHint(field.status ?? "")
                if let status = field.status {
                    // The field's hint already says it to VoiceOver.
                    Text(status)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(field.accent.map { AnyShapeStyle($0.color) } ?? AnyShapeStyle(.secondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                        .animation(.easeInOut(duration: 0.18), value: field.accent)
                        // A click on the status line types into the field,
                        // as a click on the text does.
                        .contentShape(Rectangle())
                        .onTapGesture { focusedField = key }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background { fieldBox(field.accent, focused: focusedField == key) }
        }
    }

    /// A one-line field's box. Without an accent it is the text background
    /// with a separator, a stronger grey while focused, never a colour a
    /// Plugin could have meant as a status; with
    /// one it is a tint of that system colour, a border and a faint glow,
    /// each stronger while focused, so the status reads as the user types.
    /// A change of colour is animated.
    private func fieldBox(_ accent: PluginViewAccent?, focused: Bool) -> some View {
        PluginFieldBox(accent: accent, focused: focused)
    }

    private func text(_ key: String) -> Binding<String> {
        Binding(get: { model.text(of: key) }, set: { model.edit(key, to: .string($0)) })
    }

    // MARK: - Detail

    private func detailView(_ detail: PluginViewDetail) -> some View {
        ScrollView {
            // Sections sit on one quiet surface, parted by a hairline: the
            // only hairline on the page (#139).
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(detail.sections.enumerated()), id: \.element.id) { index, section in
                    if index > 0 {
                        Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 0.5)
                    }
                    sectionView(section, at: index)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GeometryReader { proxy in
                Color.clear.preference(key: DetailHeightKey.self, value: proxy.size.height)
            })
        }
        // Before the first measurement a guess from the number of sections
        // stands in, so the detail is never drawn at no height.
        .frame(height: fills ? nil : min(max(detailHeight, CGFloat(detail.sections.count) * 64), 380))
        // In a panel the user sized, the Detail takes the height left.
        .frame(minHeight: fills ? 64 : nil, maxHeight: fills ? .infinity : nil)
        .onPreferenceChange(DetailHeightKey.self) { detailHeight = $0 }
    }

    private func sectionView(_ section: PluginViewSection, at index: Int) -> some View {
        let content = model.content(of: section)
        let label = PluginViewModel.label(of: section, at: index)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let title = section.title {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 8)
                if content.copyableText != nil {
                    Button { model.copy(section) } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .foregroundStyle(.secondary)
                        .help(localized("Copy"))
                        .accessibilityLabel(PluginViewModel.copyLabel(of: section, at: index))
                }
            }
            switch content {
            case .markdown(let blocks):
                PluginViewMarkdownText(blocks: blocks)
            case .fetched(.loading):
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(localized("Loading…")).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(localized("\(label) is loading"))
            case .fetched(.text(let text)), .fetched(.delivered(let text)):
                Text(text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            case .fetched(.failed(let message)):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    // MARK: - Actions

    private var actionsRow: some View {
        PluginViewFlowLayout(spacing: 6) {
            ForEach(Array(model.description.actions.enumerated()), id: \.offset) { index, action in
                Button { model.choose(action) } label: {
                    HStack(spacing: 6) {
                        Text(action.title)
                        if let target = model.insertionTargetLabel(of: action) {
                            // The Host names the App the action inserts into.
                            Text(target).foregroundStyle(.secondary)
                        }
                        if let shortcut = action.shortcut { PluginShortcutChip(text: shortcut.displayText) }
                    }
                }
                    .pluginActionButton(prominent: index == 0 && action.shortcut == nil && model.description.form == nil)
                    .modifier(PluginViewShortcutModifier(
                        shortcut: action.shortcut,
                        // Without a form, Return chooses the first action.
                        isDefault: index == 0 && action.shortcut == nil && model.description.form == nil
                    ))
                    .help(action.shortcut.map { "\(model.actionLabel(action)) (\($0.displayText))" } ?? model.actionLabel(action))
                    .accessibilityLabel(model.actionLabel(action))
                    .accessibilityHint(action.shortcut?.displayText ?? "")
            }
        }
    }
}

/// Detail text in the Markdown subset: paragraphs with bold, italic, inline
/// code and links, and code blocks in a monospaced font.
struct PluginViewMarkdownText: View {
    let blocks: [PluginViewMarkdown.Block]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let runs):
                    Text(Self.attributed(runs))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .code(let code):
                    ScrollView(.horizontal) {
                        Text(code)
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityLabel(code)
                }
            }
        }
    }

    static func attributed(_ runs: [PluginViewMarkdown.Inline]) -> AttributedString {
        var result = AttributedString()
        for run in runs {
            var piece: AttributedString
            let style: PluginViewMarkdown.Style
            switch run {
            case .text(let text, let runStyle):
                piece = AttributedString(text)
                style = runStyle
            case .link(let text, let url, let runStyle):
                piece = AttributedString(text)
                piece.link = url
                style = runStyle
            }
            var intent: InlinePresentationIntent = []
            if style.contains(.bold) { intent.insert(.stronglyEmphasized) }
            if style.contains(.italic) { intent.insert(.emphasized) }
            if style.contains(.code) { intent.insert(.code) }
            if !intent.isEmpty { piece.inlinePresentationIntent = intent }
            result += piece
        }
        return result
    }
}

/// An action's keyboard shortcut, or Return for the default action.
private struct PluginViewShortcutModifier: ViewModifier {
    let shortcut: PluginViewShortcut?
    let isDefault: Bool

    func body(content: Content) -> some View {
        if let shortcut {
            content.keyboardShortcut(Self.key(shortcut), modifiers: Self.modifiers(shortcut))
        } else if isDefault {
            content.keyboardShortcut(.defaultAction)
        } else {
            content
        }
    }

    private static func key(_ shortcut: PluginViewShortcut) -> KeyEquivalent {
        shortcut.key == "return" ? .return : KeyEquivalent(Character(shortcut.key))
    }

    private static func modifiers(_ shortcut: PluginViewShortcut) -> EventModifiers {
        var modifiers: EventModifiers = []
        if shortcut.modifiers.contains(.command) { modifiers.insert(.command) }
        if shortcut.modifiers.contains(.control) { modifiers.insert(.control) }
        if shortcut.modifiers.contains(.option) { modifiers.insert(.option) }
        if shortcut.modifiers.contains(.shift) { modifiers.insert(.shift) }
        return modifiers
    }
}

/// Lays its children out in rows, wrapping to a new row when one is full.
struct PluginViewFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = self.rows(for: subviews, width: proposal.width ?? .infinity)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: min(width, proposal.width ?? width), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(for subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if !current.indices.isEmpty, needed > width {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

private struct DetailHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

extension PluginViewAccent {
    /// The SwiftUI system colour of the same name, which adapts to light and
    /// dark appearance and to Increase Contrast by itself.
    var color: Color {
        switch self {
        case .blue: return .blue
        case .indigo: return .indigo
        case .purple: return .purple
        case .pink: return .pink
        case .red: return .red
        case .orange: return .orange
        case .green: return .green
        case .teal: return .teal
        case .gray: return .gray
        }
    }

    var nsColor: NSColor {
        switch self {
        case .blue: return .systemBlue
        case .indigo: return .systemIndigo
        case .purple: return .systemPurple
        case .pink: return .systemPink
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .green: return .systemGreen
        case .teal: return .systemTeal
        case .gray: return .systemGray
        }
    }
}
