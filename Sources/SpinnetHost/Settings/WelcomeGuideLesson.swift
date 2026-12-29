import AppKit
import SpinnetCore

enum WelcomeGuideLesson {
    struct Act: Equatable {
        let title: String
        let detail: String
        let front: FrontApp
        let slot: Int
        let before: WelcomeGuideScene
        let after: [WelcomeGuideScene]
    }

    enum FrontApp: Equatable { case any, finder, codeEditor }

    static var acts: [Act] {
        [
            Act(title: localized("Centre Window"), detail: localized("Moves the window in front to the middle of the screen."),
                front: .any, slot: 0, before: .document(.aside), after: [.document(.centred)]),
            Act(title: localized("Maximise Window"), detail: localized("Lets it fill the screen."),
                front: .any, slot: 1, before: .document(.centred), after: [.document(.maximised)]),
            Act(title: localized("Clipboard History"),
                detail: localized("Pastes something you copied earlier. It asks you before it keeps any copies."),
                front: .any, slot: 2, before: .document(.maximised),
                after: [.document(.maximised, history: true), .document(.maximised, pasted: true)]),
            Act(title: localized("Go Up One Folder"), detail: localized("In Finder, opens the folder that holds this one."),
                front: .finder, slot: 0, before: .finder(.invoices), after: [.finder(.documents)]),
            Act(title: localized("Show / Hide Hidden Files"),
                detail: localized("In Finder, shows the files whose names start with a dot."),
                front: .finder, slot: 2, before: .finder(.documents), after: [.finder(.documents, showsHidden: true)]),
            Act(title: localized("Go to Directory"),
                detail: localized("In an Open or Save panel, jumps to the folder you chose."),
                front: .codeEditor, slot: 0, before: .openPanel(.documents), after: [.openPanel(.website)])
        ]
    }
}

extension WelcomeGuideLesson.FrontApp {
    var slots: [EditorMenuSlot] {
        let own: [(String, String)] = switch self {
        case .any: []
        case .finder: [
            (localized("Go Up One Folder"), "arrow.turn.left.up"),
            (localized("Copy Path"), "point.topleft.down.curvedto.point.bottomright.up"),
            (localized("Show / Hide Hidden Files"), "eye.slash"),
            (localized("Open in Terminal"), "terminal")
        ]
        case .codeEditor: [(localized("Go to Directory"), "arrowshape.turn.up.right")]
        }
        let everywhere: [(String, String)] = [
            (localized("Centre Window"), "rectangle.center.inset.filled"),
            (localized("Maximise Window"), "rectangle.inset.filled"),
            (localized("Clipboard History"), "list.clipboard"),
            (localized("Smart Jump"), "arrow.up.forward.app"),
            (localized("Screenshot"), "camera.viewfinder"),
            (localized("Copy Selected Text"), "doc.on.doc"),
            (localized("Paste"), "doc.on.clipboard"),
            (localized("Open URL"), "link")
        ]
        return everywhere.indices.map { index in
            let (title, symbol) = index < own.count ? own[index] : everywhere[index]
            return EditorMenuSlot(id: Self.slotIDs[index],
                                  presentation: RadialMenuView.previewSlot(title: title, icon: MenuItemIcon(symbolName: symbol)) ?? .empty)
        }
    }

    private static let slotIDs = (0..<8).map { _ in UUID() }

    var name: String {
        switch self {
        case .any: localized("Notes")
        case .finder: localized("Finder")
        case .codeEditor: localized("Code Editor")
        }
    }

    var centre: MenuEditorCentre {
        switch self {
        case .any: .defaultMenu
        case .finder: MenuEditorCentre(appName: name, appIcon: Self.finderIcon)
        case .codeEditor: MenuEditorCentre(appName: name, appIcon: Self.codeEditorIcon)
        }
    }

    private static let finderIcon = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app") // Not localized: a path

    private static let codeEditorIcon = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
        let tile = NSBezierPath(roundedRect: rect.insetBy(dx: 5, dy: 5), xRadius: 13, yRadius: 13)
        let accent = HostStyle.accentGradient
        NSGradient(starting: accent.top, ending: accent.bottom)?.draw(in: tile, angle: -90)
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        LucideIcon.code.draw(at: CGPoint(x: rect.midX, y: rect.midY), size: 32, color: .white, in: context)
        return true
    }
}

final class WelcomeGuideLessonView: WelcomeGuideColumnView {
    private let rows: [WelcomeGuideRowView]
    private let acts = WelcomeGuideLesson.acts

    init(onPlay: @escaping (Int) -> Void) {
        rows = acts.enumerated().map { index, act in
            let row = WelcomeGuideRowView(.number(index + 1), title: act.title, detail: act.detail, isCurrent: false)
            row.onPress = { onPlay(index) }
            return row
        }
        super.init()
        appendText(localized("Some work in every App, others only in one. Click a line to play it again."))
        appendCard(rows, bottom: HostStyle.Settings.Space.s4)
        appendText(localized("To add an App’s own Actions, choose the App above the Menu in the Menu Editor."),
                   color: HostStyle.Chrome.secondary)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func show(act current: Int) {
        for (index, row) in rows.enumerated() {
            row.update(.number(index + 1), title: acts[index].title, detail: acts[index].detail, isCurrent: index == current)
        }
    }
}
