import AppKit
import SpinnetCore

/// The two kinds of Plugin the Welcome Guide's stage plays: the ones for
/// every App, on the default Menu, and the ones for one App, in its App
/// Override. Everything is drawn: nothing runs, and nothing is saved.
enum WelcomeGuideLesson: Equatable {
    case everyApp
    case oneApp

    /// One run of an Action on the stage.
    struct Act: Equatable {
        let title: String
        let detail: String
        let front: FrontApp
        let slot: Int
        let before: WelcomeGuideScene
        /// What the Action does, one after another.
        let after: [WelcomeGuideScene]
    }

    /// The App in front on the stage, whose Menu opens.
    enum FrontApp: Equatable { case any, finder, codeEditor }

    var acts: [Act] {
        switch self {
        case .everyApp:
            [
                Act(title: localized("Centre Window"), detail: localized("Moves the window in front to the middle of the screen."),
                    front: .any, slot: 0, before: .document(.aside), after: [.document(.centred)]),
                Act(title: localized("Maximise Window"), detail: localized("Lets it fill the screen."),
                    front: .any, slot: 1, before: .document(.centred), after: [.document(.maximised)]),
                Act(title: localized("Restore Window"), detail: localized("Puts it back where it was."),
                    front: .any, slot: 2, before: .document(.maximised), after: [.document(.centred)]),
                Act(title: localized("Clipboard History"),
                    detail: localized("Pastes something you copied earlier. It asks you before it keeps any copies."),
                    front: .any, slot: 3, before: .document(.centred),
                    after: [.document(.centred, history: true), .document(.centred, pasted: true)])
            ]
        case .oneApp:
            [
                Act(title: localized("Go Up One Folder"), detail: localized("In Finder, opens the folder that holds this one."),
                    front: .finder, slot: 0, before: .finder(.invoices), after: [.finder(.documents)]),
                Act(title: localized("Show / Hide Hidden Files"),
                    detail: localized("In Finder, shows the files whose names start with a dot."),
                    front: .finder, slot: 2, before: .finder(.documents), after: [.finder(.documents, showsHidden: true)]),
                Act(title: localized("Go to Directory"),
                    detail: localized("In an Open or Save panel, such as a code editor’s, jumps to the folder you chose."),
                    front: .codeEditor, slot: 0, before: .openPanel(.documents), after: [.openPanel(.website)])
            ]
        }
    }
}

extension WelcomeGuideLesson.FrontApp {
    /// The Menu that opens in this App. An App Override replaces some Slots;
    /// the others keep the default Menu's Menu Items.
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
            (localized("Restore Window"), "arrow.uturn.backward"),
            (localized("Clipboard History"), "list.clipboard"),
            (localized("Smart Jump"), "arrow.up.forward.app"),
            (localized("Screenshot"), "camera.viewfinder"),
            (localized("Copy Selected Text"), "doc.on.doc"),
            (localized("Paste"), "doc.on.clipboard")
        ]
        return everywhere.indices.map { index in
            let (title, symbol) = index < own.count ? own[index] : everywhere[index]
            return EditorMenuSlot(id: Self.slotIDs[index],
                                  presentation: RadialMenuView.previewSlot(title: title, icon: MenuItemIcon(symbolName: symbol)) ?? .empty)
        }
    }

    private static let slotIDs = (0..<8).map { _ in UUID() }

    /// The App's name, as the menu bar on the stage and the centre show it.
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

    /// No App in particular: an App icon's shape around Lucide's code glyph.
    private static let codeEditorIcon = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
        let tile = NSBezierPath(roundedRect: rect.insetBy(dx: 5, dy: 5), xRadius: 13, yRadius: 13)
        let accent = HostStyle.accentGradient
        NSGradient(starting: accent.top, ending: accent.bottom)?.draw(in: tile, angle: -90)
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        LucideIcon.code.draw(at: CGPoint(x: rect.midX, y: rect.midY), size: 32, color: .white, in: context)
        return true
    }
}

/// The step's column: what the lesson says, and one line for each run on the
/// stage, lit while it plays. A click plays it again.
final class WelcomeGuideLessonView: WelcomeGuideColumnView {
    private let rows: [WelcomeGuideRowView]
    private let acts: [WelcomeGuideLesson.Act]

    init(_ lesson: WelcomeGuideLesson, onPlay: @escaping (Int) -> Void) {
        let acts = lesson.acts
        self.acts = acts
        rows = acts.enumerated().map { index, act in
            let row = WelcomeGuideRowView(.number(index + 1), title: act.title, detail: act.detail, isCurrent: false)
            row.onPress = { onPlay(index) }
            return row
        }
        super.init()
        switch lesson {
        case .everyApp:
            appendText(localized("Some Plugins work in every App. On the default Menu, they are there wherever you open it. Click a line to play it again."))
        case .oneApp:
            appendText(localized("Others belong to one App. An App Override puts them on the Menu only while that App is in front. Click a line to play it again."))
        }
        appendCard(rows, bottom: HostStyle.Settings.Space.s4)
        switch lesson {
        case .everyApp:
            appendText(localized("The first three are Actions of one Plugin, Window Position. Find it and Clipboard History in the Marketplace."),
                       color: HostStyle.Chrome.secondary)
        case .oneApp:
            appendText(localized("To set one up, choose the App above the Menu in the Menu Editor, then drag its Plugins in."),
                       color: HostStyle.Chrome.secondary)
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func show(act current: Int) {
        for (index, row) in rows.enumerated() {
            row.update(.number(index + 1), title: acts[index].title, detail: acts[index].detail, isCurrent: index == current)
        }
    }
}
