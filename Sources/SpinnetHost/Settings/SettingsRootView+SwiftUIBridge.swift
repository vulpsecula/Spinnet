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
    OpenMenuPanelView(trigger: model.trigger, privacy: model.privacy, onMouseCaptureChanged: model.onMouseCaptureChanged,
                      openAccessibilitySettings: openAccessibilitySettings, onPointerLeft: onPointerLeft, onExit: onExit)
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
