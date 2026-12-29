import AppKit

struct HostUndoSteps {
    let undo: () throws -> Void
    var discard: () -> Void = {}
}

final class HostUndoPresenter {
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

    func suggest(_ title: String, detail: String? = nil, symbol: String? = "exclamationmark.circle", action: String, perform: @escaping () -> Void) {
        end()
        toast.present(for: Self.duration) { chip in
            chip.text = title
            chip.reason = detail
            chip.symbolName = symbol
            chip.setAction(action, accessibilityLabel: action) { [weak self] in
                self?.toast.dismiss()
                perform()
            }
        }
    }

    func tell(_ title: String, detail: String? = nil, for duration: TimeInterval = 3) {
        end()
        toast.present(for: duration) { chip in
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

    func end(_ offer: Offer?) {
        if let offer, offer == standing { end() }
    }

    func end() {
        guard let steps else { return }
        self.steps = nil
        standing = nil
        toast.dismiss()
        steps.discard()
    }

    var shown: (title: String, detail: String?)? {
        toast.presentationSnapshot.isVisible ? (toast.shownChip.text, toast.shownChip.reason) : nil
    }
    var isOffering: Bool { steps != nil }
    var shownAction: NSButton? { toast.presentationSnapshot.isVisible ? toast.shownChip.actionControl : nil }
}
