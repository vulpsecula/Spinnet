import AppKit
import SwiftUI

@MainActor
func makeSettingsPageHost<Content: View>(appearance: MenuAppearanceModel, soft: Bool, page: SettingsPage? = nil,
                                         @ViewBuilder content: @escaping () -> Content) -> NSView {
    let hosting = NSHostingView(rootView: SettingsTextEnvironment(appearance: appearance) {
        GeometryReader { stage in
            HStack(spacing: 0) {
                if let page {
                    contentForPage(content, page: page)
                } else {
                    content().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .environment(\.settingsStage, SettingsStageInfo(size: stage.size, soft: soft))
        }
        .coordinateSpace(name: StageGlass.space)
        .ignoresSafeArea()
    })
    hosting.sizingOptions = []
    return hosting
}

private func contentForPage<Content: View>(_ content: () -> Content, page: SettingsPage) -> some View {
    content()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("\(page.title) Page Content"))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
}

@MainActor
func makeSettingsSheetHost<Content: View>(appearance: MenuAppearanceModel,
                                          @ViewBuilder content: @escaping () -> Content) -> NSViewController {
    let hosting = NSHostingController(rootView: SettingsTextEnvironment(appearance: appearance, content: content))
    // The window reads the hosted frame when it creates the native sheet.
    hosting.view.setFrameSize(hosting.view.fittingSize)
    return hosting
}

@MainActor
func makeOpenMenuPanelHost(model: SettingsWindowModel, openAccessibilitySettings: @escaping () -> Void,
                           onPointerLeft: @escaping () -> Void, onExit: @escaping () -> Void) -> NSView {
    let hosting = SettingsPanelHostingView(rootView: SettingsTextEnvironment(appearance: model.appearance) {
        OpenMenuPanel(trigger: model.trigger, privacy: model.privacy, onMouseCaptureChanged: model.onMouseCaptureChanged,
                      openAccessibilitySettings: openAccessibilitySettings, onPointerLeft: onPointerLeft)
            // SwiftUI applies each shadow to the panel's drawing primitives.
            // The glass and its shadows are drawn by the AppKit container.
            .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.24), radius: 25, y: 18)
            .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.08), radius: 3, y: 2)
            .ignoresSafeArea()
            .onExitCommand(perform: onExit)
    })
    hosting.sizingOptions = [.intrinsicContentSize]
    if #available(macOS 13.3, *) { hosting.safeAreaRegions = [] }
    return hosting
}

private final class SettingsPanelHostingView<Content: View>: NSHostingView<Content> {
    // The panel is already positioned in the window's full-size content.
    // It has no title-bar inset of its own, including on macOS 13.0–13.2.
    override var safeAreaInsets: NSEdgeInsets { NSEdgeInsets() }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        let value = super.accessibilityAttributeValue(attribute)
        return attribute == .children ? visibleChildren(value as? [Any]) : value
    }

    override func accessibilityChildren() -> [Any]? {
        visibleChildren(super.accessibilityChildren())
    }

    private func visibleChildren(_ children: [Any]?) -> [Any]? {
        children?.filter { child in
            guard let shortcut = child as? ShortcutCaptureView else { return true }
            return shortcut.wantsKeyboard
        }
    }
}

private struct SettingsTextEnvironment<Content: View>: View {
    @ObservedObject var appearance: MenuAppearanceModel
    @ViewBuilder let content: Content

    var body: some View {
        content
            .hostFont(size: 13)
            .environment(\.hostTextScale, CGFloat(appearance.textScale))
    }
}
