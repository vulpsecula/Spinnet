import AppKit

/// How a change already made is taken back, and what ends that chance.
struct HostUndoSteps {
    let undo: () throws -> Void
    /// Deletes what was kept aside for `undo`.
    var discard: () -> Void = {}
}

/// Offers Undo for a change already made, in place of a question before it:
/// the toast's inverse chip says what changed and stays 8 s. One offer stands
/// at a time; the next one, or quitting, ends it for good. What only has to
/// be said, or asks for one thing to be done, shows in the same place.
final class HostUndoPresenter {
    /// One offer, so whoever made it ends that one and no other.
    struct Offer: Equatable { fileprivate let id = UUID() }

    static let duration: TimeInterval = 8

    private let makeToast: () -> HostToastPresenter
    private lazy var toast: HostToastPresenter = {
        let toast = makeToast()
        toast.onTimeout = { [weak self] in self?.end() }
        return toast
    }()
    private var steps: HostUndoSteps?
    private var standing: Offer?

    init(makeToast: @escaping () -> HostToastPresenter = {
        HostToastPresenter(accessibilityLabel: localized("Spinnet feedback"))
    }) {
        self.makeToast = makeToast
    }

    @discardableResult
    func offer(_ title: String, detail: String? = nil, _ steps: HostUndoSteps) -> Offer {
        end()
        self.steps = steps
        let offer = Offer()
        standing = offer
        toast.present(for: Self.duration) { chip in
            chip.text = title
            chip.reason = detail
            chip.symbolName = nil
            chip.setAction(localized("Undo"), accessibilityLabel: localized("Undo")) { [weak self] in self?.undo() }
        }
        return offer
    }

    /// Names what the user can do next, with the button that does it.
    func suggest(_ title: String, detail: String? = nil, action: String, perform: @escaping () -> Void) {
        end()
        toast.present(for: Self.duration) { chip in
            chip.text = title
            chip.reason = detail
            chip.symbolName = "exclamationmark.circle"
            chip.setAction(action, accessibilityLabel: action) { [weak self] in
                self?.toast.dismiss()
                perform()
            }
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
        standing = nil
        toast.dismiss()
        do { try steps.undo() } catch {
            tell(localized("Undo failed"), detail: localizedFailure(error))
        }
    }

    /// Makes the change of `offer` final, if that offer still stands.
    func end(_ offer: Offer?) {
        if let offer, offer == standing { end() }
    }

    /// Makes the last change final.
    func end() {
        guard let steps else { return }
        self.steps = nil
        standing = nil
        toast.dismiss()
        steps.discard()
    }

    /// For tests: what the chip says while an Undo or a message shows.
    var shown: (title: String, detail: String?)? {
        toast.presentationSnapshot.isVisible ? (toast.shownChip.text, toast.shownChip.reason) : nil
    }
    var isOffering: Bool { steps != nil }
    /// For tests: the button of the chip that shows.
    var shownAction: NSButton? { toast.presentationSnapshot.isVisible ? toast.shownChip.actionControl : nil }
}
