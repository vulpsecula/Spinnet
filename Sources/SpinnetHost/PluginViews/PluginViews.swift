import AppKit
import Combine
import SpinnetCore

struct PluginViewEnvironment {
    let hostActions: PluginViewHostActions
    let sections: HostFetchedSectionProvider
    let settingsFields: (PluginID) -> [CommandConfigurationField]
    let pluginName: (PluginID) -> String
    let repair: (PluginViewRepairRoute, PluginID) -> Void
    let copy: (String) -> Void
    let schedule: (TimeInterval, @escaping () -> Void) -> Void
    let report: (String) -> Void
    let hostToast: (String) -> Void
    var insertionTargets: InsertionTargetTracker? = nil
    var images: PluginPageImageProvider? = nil
    var sources: HostRunSources? = nil
    var activities: HostActivities? = nil
    var actionTitle: (ActionConfiguration) -> String = { $0.title }
}

enum PluginViewSectionContent: Equatable {
    case markdown([PluginViewMarkdown.Block])
    case fetched(HostFetchedSectionState)

    var copyableText: String? {
        switch self {
        case .markdown(let blocks): return PluginViewMarkdown.plainText(of: blocks)
        case .fetched(.text(let text)), .fetched(.delivered(let text)): return text
        case .fetched: return nil
        }
    }
}

final class PluginViewModel: ObservableObject {
    let session: PluginViewSession
    @Published private(set) var description: PluginViewDescription
    @Published private(set) var values: [String: JSONValue] = [:]
    @Published var isPinned = false
    @Published private(set) var isBusy = false
    @Published private(set) var eventError: ActionFailure?
    @Published private(set) var hostError: ActionFailure?
    @Published private(set) var toast: String?
    @Published private(set) var sectionRevision = 0
    var origin: PluginViewOrigin?
    @Published private(set) var isPerformingOperation = false
    @Published private(set) var operationProgress: String?

    private let environment: PluginViewEnvironment
    private var toastCount = 0
    private(set) var view: JSONValue
    private var targetChanges: AnyCancellable?

    init(session: PluginViewSession, presentation: PluginViewPresentation, description: PluginViewDescription,
         environment: PluginViewEnvironment) {
        self.session = session
        self.description = description
        self.environment = environment
        view = presentation.view
        update(presentation, description: description, newView: true, answersTyping: false, presentedAnew: true)
        if session.showsInsertionTargets {
            targetChanges = environment.insertionTargets?.objectWillChange.sink { [weak self] _ in
                self?.objectWillChange.send()
            }
        }
    }

    var showsInsertionTargets: Bool { session.showsInsertionTargets && environment.insertionTargets != nil }

    var insertionTargetApp: InsertionTargetApp? { environment.insertionTargets?.current }
    var insertionTargetName: String? { insertionTargetApp?.name }

    var insertionTargetLine: String? {
        guard showsInsertionTargets, description.showsInsertionTarget else { return nil }
        return insertionTargetName.map { localized("Inserts into \($0)") } ?? Self.noInsertionTarget
    }

    func insertionTargetLabel(of action: PluginViewAction) -> String? {
        guard showsInsertionTargets, case .standard(.insertText, _) = action.kind else { return nil }
        return insertionTargetName.map { localized("into \($0)") } ?? Self.noInsertionTarget
    }

    static var noInsertionTarget: String { localized("No App to insert into") }

    private func shownInsertionTarget(namedByTheView names: Bool) -> InsertionTargetCapture {
        guard showsInsertionTargets, names, let targets = environment.insertionTargets else { return .notShown }
        return targets.capture()
    }

    var title: String { description.title }
    var pluginName: String { environment.pluginName(session.pluginID) }

    var error: ActionFailure? { hostError ?? eventError }
    var repairRoute: PluginViewRepairRoute? { error.flatMap(PluginViewRepairRoute.init) }

    /// A field keeps what the user entered while the answer to their own typing
    /// arrives, so a slow answer never undoes a keystroke. Any other new view
    /// sets each field to the value it describes.
    func update(_ presentation: PluginViewPresentation, description: PluginViewDescription, newView: Bool,
                answersTyping: Bool, presentedAnew: Bool) {
        view = presentation.view
        self.description = description
        isBusy = presentation.isBusy
        isPerformingOperation = presentation.isPerformingOperation
        operationProgress = presentation.operationProgress
        eventError = presentation.error
        if presentedAnew { hostError = nil }
        guard newView else { return }
        var updated: [String: JSONValue] = [:]
        for field in description.form?.fields ?? [] {
            if answersTyping, let typed = values[field.key], typed.hasSameKind(as: field.value) {
                updated[field.key] = typed
            } else {
                updated[field.key] = field.value
            }
        }
        values = updated
    }

    func edit(_ key: String, to value: JSONValue) {
        guard values[key] != nil, values[key] != value else { return }
        values[key] = value
        hostError = nil
        session.send(.fieldChanged(field: key, values: .object(values)))
    }

    func text(of key: String) -> String {
        if case .string(let text)? = values[key] { return text }
        return ""
    }

    func submit() {
        guard description.form != nil else { return }
        hostError = nil
        session.send(.submitted(values: .object(values)),
                     insertionTarget: shownInsertionTarget(namedByTheView: description.showsInsertionTarget))
    }

    func choose(_ action: PluginViewAction) {
        hostError = nil
        switch action.kind {
        case .event(let id):
            session.send(.actionChosen(id),
                         insertionTarget: shownInsertionTarget(namedByTheView: description.showsInsertionTarget))
        case .standard(let standard, let closesView):
            perform(standard, closingView: closesView)
        }
    }

    func open(_ url: URL) {
        hostError = nil
        perform(.openURL(url.absoluteString), closingView: false)
    }

    /// Performs a standard action and closes the view if asked once it has
    /// succeeded, unless the user pinned it. Inserted text is typed only after the Host brings its App
    /// forward, which takes the keyboard from this view, so a view that
    /// closes on inserting closes as soon as the insert is under way, and
    /// a later failure is shown in the view if it is still open, or else as
    /// the Host's message.
    private func perform(_ standard: PluginViewStandardAction, closingView: Bool) {
        let finishedAtOnce = FinishedAtOnce()
        var target = PluginViewInsertionTarget.origin(origin)
        if showsInsertionTargets, case .insertText = standard {
            target = .shown(shownInsertionTarget(namedByTheView: true))
        }
        do {
            try environment.hostActions.perform(standard, for: session.action, insertingInto: target) { [weak self] error in
                guard !finishedAtOnce.returned else {
                    self?.finishedLater(error)
                    return
                }
                finishedAtOnce.outcome = .some(error)
            }
        } catch {
            hostError = environment.hostActions.failure(error, for: session.action)
            return
        }
        finishedAtOnce.returned = true
        if case .some(let error?) = finishedAtOnce.outcome {
            hostError = environment.hostActions.failure(error, for: session.action)
            return
        }
        if closingView, !isPinned { session.close() }
    }

    private func finishedLater(_ error: PluginHostServiceError?) {
        guard let error else { return }
        let failure = environment.hostActions.failure(error, for: session.action)
        if session.isEnded {
            environment.report("\(pluginName) — \(environment.actionTitle(session.action)): \(failure.message)")
        } else {
            hostError = failure
        }
    }

    private final class FinishedAtOnce {
        var returned = false
        var outcome: PluginHostServiceError??
    }

    func repair() {
        guard let route = repairRoute else { return }
        environment.repair(route, session.pluginID)
    }

    func settingValue(_ control: PluginViewSettingControl) -> JSONValue {
        environment.hostActions.value(of: control, pluginID: session.pluginID)
    }

    func changeSetting(_ control: PluginViewSettingControl, to value: JSONValue) {
        hostError = nil
        do {
            let event = try environment.hostActions.changeSetting(control.key, to: value, pluginID: session.pluginID)
            objectWillChange.send()
            session.send(event)
        } catch {
            hostError = environment.hostActions.failure(error, for: session.action)
        }
    }

    func swapTarget(of control: PluginViewSettingControl) -> PluginViewSettingControl? {
        guard let key = control.swapWith else { return nil }
        return description.settings.first { $0.key == key }
    }

    func swapSettings(_ control: PluginViewSettingControl) {
        guard let other = swapTarget(of: control) else { return }
        hostError = nil
        do {
            let event = try environment.hostActions.swapSettings(control.key, other.key, pluginID: session.pluginID)
            objectWillChange.send()
            session.send(event)
        } catch {
            hostError = environment.hostActions.failure(error, for: session.action)
        }
    }

    static func swapLabel(_ control: PluginViewSettingControl, with other: PluginViewSettingControl) -> String {
        localized("Swap \(control.title) and \(other.title)")
    }

    func content(of section: PluginViewSection) -> PluginViewSectionContent {
        if section.isHostFetched {
            let state = environment.sections.state(ofSection: section.id, in: session)
            if case .delivered(let text) = state { return .markdown(PluginViewMarkdown.parse(text)) }
            return .fetched(state)
        }
        return .markdown(PluginViewMarkdown.parse(section.text ?? ""))
    }

    func copy(_ section: PluginViewSection) {
        guard let text = content(of: section).copyableText else { return }
        environment.copy(text)
    }

    func sectionChanged(_ id: String) {
        sectionRevision += 1
    }

    func showToast(_ text: String) {
        toast = text
        toastCount += 1
        let shown = toastCount
        environment.schedule(Self.toastDuration) { [weak self] in
            guard let self, self.toastCount == shown else { return }
            self.toast = nil
        }
    }

    static let toastDuration: TimeInterval = 2

    func close() { session.close() }

    var accessibilityLabels: [String] {
        var labels = [title, Self.pinLabel(isPinned), Self.closeLabel]
        for control in description.settings {
            labels.append(control.title)
            if let other = swapTarget(of: control) { labels.append(Self.swapLabel(control, with: other)) }
        }
        if let form = description.form {
            labels += form.fields.map(\.title) + (form.submitsOnReturn ? [] : [form.submitTitle])
        }
        for (index, section) in (description.detail?.sections ?? []).enumerated() {
            labels.append(Self.label(of: section, at: index))
            if content(of: section).copyableText != nil { labels.append(Self.copyLabel(of: section, at: index)) }
        }
        if let line = insertionTargetLine { labels.append(line) }
        labels += description.actions.map(actionLabel)
        if isBusy { labels.append(Self.busyLabel) }
        if isPerformingOperation { labels.append(operationProgress ?? Self.operationBusyLabel) }
        if let error { labels.append(error.message) }
        if let route = repairRoute { labels.append(route.localizedTitle) }
        if let toast { labels.append(toast) }
        return labels
    }

    static var closeLabel: String { localized("Close the view") }
    static var busyLabel: String { localized("Working") }
    static var operationBusyLabel: String { localized("Performing the request") }

    func actionLabel(_ action: PluginViewAction) -> String {
        insertionTargetLabel(of: action).map { "\(action.title), \($0)" } ?? action.title
    }

    static func pinLabel(_ isPinned: Bool) -> String { isPinned ? localized("Unpin the view") : localized("Pin the view") }

    static func label(of section: PluginViewSection, at index: Int) -> String {
        section.title ?? localized("Details \(index + 1)")
    }

    static func copyLabel(of section: PluginViewSection, at index: Int) -> String {
        localized("Copy \(label(of: section, at: index))")
    }
}

private extension JSONValue {
    func hasSameKind(as other: JSONValue) -> Bool {
        switch (self, other) {
        case (.string, .string), (.bool, .bool): return true
        default: return false
        }
    }
}

protocol PluginViewWindow: AnyObject {
    var onResignKey: (() -> Void)? { get set }
    var onUserClose: (() -> Void)? { get set }
    var title: String { get set }
    var resizing: PluginPageResizing? { get set }
    /// Whether the window floats above other Apps' windows. Only a pinned
    /// view does: macOS's window-capture highlight tints only normal-level
    /// windows, and an unpinned view closes once another App takes focus.
    var floats: Bool { get set }
    var geometry: PluginPanelGeometry { get }
    var isFrontmost: Bool { get }
    var onGeometryChange: ((PluginPanelGeometry) -> Void)? { get set }
    func show(near pointer: NSPoint, restoring pinned: PluginPanelGeometry?)
    func focus()
    func close()
    var confirmationHost: HostConfirmingPanel? { get }
}

extension PluginViewWindow {
    var confirmationHost: HostConfirmingPanel? { nil }
}

final class PluginViewWindows: PluginViewRenderer {
    private struct Entry {
        let model: PluginViewModel?
        let page: PluginPageModel?
        let window: PluginViewWindow
        var presentationCount: Int
        var viewRevision: Int
        var pinWatch: [AnyCancellable]

        var session: PluginViewSession? { model?.session ?? page?.session }
        var isPinned: Bool { model?.isPinned ?? page?.isPinned ?? false }
    }

    private let environment: PluginViewEnvironment
    private let makeWindow: (PluginViewModel) -> PluginViewWindow
    private let makePageWindow: (PluginPageModel) -> PluginViewWindow
    private let pointer: () -> NSPoint
    private let frontmostApplication: () -> PluginViewOrigin?
    private let report: (String) -> Void
    private let pins: PluginViewPins
    private var entries: [PluginID: Entry] = [:]

    func confirmationHost(for pluginID: PluginID) -> HostConfirmingPanel? {
        entries[pluginID]?.window.confirmationHost
    }

    init(environment: PluginViewEnvironment, makeWindow: @escaping (PluginViewModel) -> PluginViewWindow,
         makePageWindow: @escaping (PluginPageModel) -> PluginViewWindow = { PluginViewPanelWindow(pageModel: $0) },
         pins: PluginViewPins = PluginViewPins(defaults: nil),
         pointer: @escaping () -> NSPoint, frontmostApplication: @escaping () -> PluginViewOrigin?,
         report: @escaping (String) -> Void) {
        self.environment = environment
        self.makeWindow = makeWindow
        self.makePageWindow = makePageWindow
        self.pointer = pointer
        self.frontmostApplication = frontmostApplication
        self.report = report
        self.pins = pins
        environment.sections.onChange = { [weak self] session, id in
            guard let entry = self?.entries[session.pluginID], entry.session === session else { return }
            entry.model?.sectionChanged(id)
        }
        environment.sources?.onChange = { [weak self] pluginID in
            self?.entries[pluginID]?.page?.sourcesChanged()
        }
        environment.images?.onChange = { [weak self] pluginID in
            self?.entries[pluginID]?.page?.imagesChanged()
        }
    }

    func model(for pluginID: PluginID) -> PluginViewModel? { entries[pluginID]?.model }

    func pageModel(for pluginID: PluginID) -> PluginPageModel? { entries[pluginID]?.page }

    func present(_ presentation: PluginViewPresentation, of session: PluginViewSession) {
        if let page = presentation.page { return present(page, presentation, of: session) }
        environment.sources?.end(pluginID: session.pluginID)
        var replaced: (isPinned: Bool, geometry: PluginPanelGeometry)?
        if let entry = entries[session.pluginID], entry.session === session, entry.page != nil {
            replaced = (entry.isPinned, entry.window.geometry)
            closeWindow(of: session)
            environment.images?.imagesPresented([], in: session)
        }
        let description: PluginViewDescription
        do {
            description = try PluginViewDescription(parsing: presentation.view,
                                                    settingsFields: environment.settingsFields(session.pluginID),
                                                    permits: session.permits)
        } catch {
            report("\(environment.pluginName(session.pluginID)) — \(environment.actionTitle(session.action)): \(error)")
            DispatchQueue.main.async { [weak session] in session?.close() }
            return
        }
        let fetched = description.detail?.sections.filter(\.isHostFetched) ?? []
        if var entry = entries[session.pluginID], let model = entry.model, model.session === session {
            let presentedAnew = session.presentationCount != entry.presentationCount
            let newView = session.viewRevision != entry.viewRevision
            model.update(presentation, description: description, newView: newView,
                         answersTyping: session.answeredEvent?.coalesces ?? false, presentedAnew: presentedAnew)
            entry.window.title = description.title
            if presentedAnew {
                model.origin = frontmostApplication()
                entry.window.focus()
            }
            entry.presentationCount = session.presentationCount
            entry.viewRevision = session.viewRevision
            entries[session.pluginID] = entry
            if newView { environment.sections.sectionsPresented(fetched, in: session) }
            return
        }
        let model = PluginViewModel(session: session, presentation: presentation, description: description,
                                    environment: environment)
        model.origin = frontmostApplication()
        let opening = opening(session.pluginID, replacing: replaced)
        model.isPinned = opening.isPinned
        let window = makeWindow(model)
        window.onResignKey = { [weak model] in
            guard let model, !model.isPinned else { return }
            model.close()
        }
        window.onUserClose = { [weak model] in model?.close() }
        let pinWatch = watchPin(model.$isPinned, of: window, for: session.pluginID) { [weak model] in
            model?.isPinned ?? false
        }
        entries[session.pluginID] = Entry(model: model, page: nil, window: window,
                                          presentationCount: session.presentationCount, viewRevision: session.viewRevision,
                                          pinWatch: pinWatch)
        environment.sections.sectionsPresented(fetched, in: session)
        show(window, for: session.pluginID, opening)
    }

    private func present(_ page: PluginPage, _ presentation: PluginViewPresentation, of session: PluginViewSession) {
        do { try environment.sources?.present(page, for: session.action, answering: session.answeredEvent) }
        catch {
            report("\(environment.pluginName(session.pluginID)): \(error)")
            DispatchQueue.main.async { [weak session] in session?.close() }
            return
        }
        var replaced: (isPinned: Bool, geometry: PluginPanelGeometry)?
        if var entry = entries[session.pluginID], entry.session === session {
            if let model = entry.page {
                let presentedAnew = session.presentationCount != entry.presentationCount
                let newView = session.viewRevision != entry.viewRevision
                model.update(presentation, page: page, newView: newView, presentedAnew: presentedAnew)
                if newView { environment.images?.imagesPresented(page.imageRequests, in: session) }
                entry.window.title = page.title
                entry.window.resizing = page.resizing
                if presentedAnew { entry.window.focus() }
                entry.presentationCount = session.presentationCount
                entry.viewRevision = session.viewRevision
                entries[session.pluginID] = entry
                return
            }
            replaced = (entry.isPinned, entry.window.geometry)
            closeWindow(of: session)
        }
        let model = PluginPageModel(session: session, presentation: presentation, page: page, environment: environment)
        let opening = opening(session.pluginID, replacing: replaced)
        model.isPinned = opening.isPinned
        let window = makePageWindow(model)
        window.title = page.title
        window.resizing = page.resizing
        window.onResignKey = { [weak model] in
            guard let model, !model.isPinned else { return }
            model.close()
        }
        window.onUserClose = { [weak model] in model?.close() }
        let pinWatch = watchPin(model.$isPinned, of: window, for: session.pluginID) { [weak model] in
            model?.isPinned ?? false
        }
        entries[session.pluginID] = Entry(model: nil, page: model, window: window,
                                          presentationCount: session.presentationCount, viewRevision: session.viewRevision,
                                          pinWatch: pinWatch)
        environment.images?.imagesPresented(page.imageRequests, in: session)
        show(window, for: session.pluginID, opening)
    }

    private func opening(_ pluginID: PluginID, replacing replaced: (isPinned: Bool, geometry: PluginPanelGeometry)?)
        -> (isPinned: Bool, restoring: PluginPanelGeometry?) {
        if let replaced { return (replaced.isPinned, replaced.isPinned ? replaced.geometry : nil) }
        let isPinned = pins.isPinned(pluginID)
        return (isPinned, isPinned ? pins.geometry(for: pluginID) : nil)
    }

    private func show(_ window: PluginViewWindow, for pluginID: PluginID,
                      _ opening: (isPinned: Bool, restoring: PluginPanelGeometry?)) {
        if let native = window as? PluginViewPanelWindow {
            native.onSourceVisibility = { [weak self, weak sources = environment.sources] visible in
                sources?.setVisible(visible, pluginID: pluginID)
                self?.entries[pluginID]?.page?.setActivityListVisible(visible)
            }
        }
        window.show(near: pointer(), restoring: opening.restoring)
        if opening.isPinned { pins.remember(window.geometry, for: pluginID) }
    }

    private func watchPin(_ pin: Published<Bool>.Publisher, of window: PluginViewWindow, for pluginID: PluginID,
                          isPinned: @escaping () -> Bool) -> [AnyCancellable] {
        let pins = pins
        window.onGeometryChange = { geometry in
            if isPinned() { pins.remember(geometry, for: pluginID) }
        }
        return [
            pin.sink { [weak window] in window?.floats = $0 },
            pin.dropFirst().removeDuplicates().sink { [weak window] pinned in
                pins.setPinned(pinned, for: pluginID)
                if pinned, let window { pins.remember(window.geometry, for: pluginID) }
            }
        ]
    }

    private func closeWindow(of session: PluginViewSession) {
        guard let entry = entries.removeValue(forKey: session.pluginID) else { return }
        entry.page?.setActivityListVisible(false)
        entry.window.onResignKey = nil
        entry.window.onUserClose = nil
        entry.window.onGeometryChange = nil
        entry.window.close()
    }

    func bringForward(_ session: PluginViewSession) {
        guard let entry = entries[session.pluginID], entry.session === session else { return }
        entry.window.focus()
    }

    func isPinned(_ session: PluginViewSession) -> Bool {
        guard let entry = entries[session.pluginID], entry.session === session else { return false }
        return entry.isPinned
    }

    func showToast(_ toast: String, in session: PluginViewSession) {
        guard let entry = entries[session.pluginID], entry.session === session else { return }
        guard entry.window.isFrontmost else { return environment.hostToast(toast) }
        entry.model?.showToast(toast)
        entry.page?.showToast(toast)
    }

    func close(_ session: PluginViewSession, because reason: PluginViewSessionEnd) {
        guard let entry = entries[session.pluginID], entry.session === session else { return }
        entries.removeValue(forKey: session.pluginID)
        entry.page?.setActivityListVisible(false)
        entry.window.onResignKey = nil
        entry.window.onUserClose = nil
        entry.window.onGeometryChange = nil
        entry.window.close()
        environment.sections.sessionEnded(session)
        environment.images?.sessionEnded(session)
        if case .failed(let failure) = reason {
            let title = entry.model?.title ?? entry.page?.title ?? environment.actionTitle(session.action)
            report(localized("\(environment.pluginName(session.pluginID)) — \(title) closed: \(failure.message)"))
        }
    }
}
