import AppKit

/// How a change already made is taken back, and what ends that chance.
struct HostUndoSteps {
    let undo: () throws -> Void
    /// Deletes what was kept aside for `undo`.
    var discard: () -> Void = {}
}

/// Offers Undo for a change already made, in place of a question before it:
/// the toast's inverse chip says what changed and stays 8 s. One offer stands
/// at a time; the next one, or quitting, ends it for good.
final class HostUndoPresenter {
    static let duration: TimeInterval = 8

    private let makeToast: () -> HostToastPresenter
    private lazy var toast: HostToastPresenter = {
        let toast = makeToast()
        toast.onTimeout = { [weak self] in self?.end() }
        return toast
    }()
    private var steps: HostUndoSteps?
    init(makeToast: @escaping () -> HostToastPresenter = {
        HostToastPresenter(accessibilityLabel: localized("Spinnet feedback"))
    }) {
        self.makeToast = makeToast
    }

    func offer(_ title: String, detail: String? = nil, _ steps: HostUndoSteps) {
        end()
        self.steps = steps
        toast.present(for: Self.duration) { chip in
            chip.text = title
            chip.reason = detail
            chip.symbolName = nil
            chip.setAction(localized("Undo"), accessibilityLabel: localized("Undo")) { [weak self] in self?.undo() }
        }
    }

    /// Says what happened when there is nothing to take back.
    func tell(_ title: String, detail: String? = nil) {
        end()
        toast.present(for: 3) { chip in
            chip.text = title
            chip.reason = detail
            chip.symbolName = detail == nil ? HostToastChip.symbol(for: title) : nil
        }
    }

    func undo() {
        guard let steps else { return }
        self.steps = nil
        toast.dismiss()
        do { try steps.undo() } catch {
            tell(localized("Undo failed"), detail: localizedFailure(error))
        }
    }

    /// Makes the last change final.
    func end() {
        guard let steps else { return }
        self.steps = nil
        toast.dismiss()
        steps.discard()
    }

    /// For tests: what the chip says while an Undo or a message shows.
    var shown: (title: String, detail: String?)? {
        toast.presentationSnapshot.isVisible ? (toast.shownChip.text, toast.shownChip.reason) : nil
    }
    var isOffering: Bool { steps != nil }
}
