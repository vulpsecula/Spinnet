import SwiftUI

/// A Phosphor glyph in SwiftUI, sized like the boards' `font-size` and
/// coloured by the foreground style.
struct Phosphor: View {
    let icon: PhosphorIcon
    var size: CGFloat = 16

    init(_ icon: PhosphorIcon, size: CGFloat = 16) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        let _ = PhosphorIcon.registered
        Text(icon.glyph)
            .font(.custom(icon.weight.rawValue, fixedSize: size))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
