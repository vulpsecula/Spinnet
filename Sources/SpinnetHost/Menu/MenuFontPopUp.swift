import AppKit
import SwiftUI

/// The Menu Font picker: every installed family, each previewed in its own
/// typeface. A SwiftUI menu Picker builds all of those items, and a font for
/// each, whenever the Appearance page appears, which made switching to the
/// page slow. This popup holds only the selected family until it opens.
struct MenuFontPopUp: NSViewRepresentable {
    @Binding var selection: String
    let options: [String]
    /// The Settings window's Text Size.
    var textScale: CGFloat = 1

    func makeNSView(context: Context) -> MenuFontPopUpButton {
        MenuFontPopUpButton(selection: selection, options: options)
    }

    func updateNSView(_ button: MenuFontPopUpButton, context: Context) {
        button.onSelect = { selection = $0 }
        button.options = options
        button.textScale = textScale
        button.selection = selection
    }
}
