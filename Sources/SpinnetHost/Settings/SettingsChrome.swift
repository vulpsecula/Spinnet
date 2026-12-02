import SwiftUI

/// A page's title and what it is for. The shell shows the page's title
/// above its stage (#143), so a page header draws nothing; a section that
/// heads part of a page, such as Developer on General, passes its own title
/// font and is drawn as a section label with its description.
@ViewBuilder
func pageHeader(title: String, description: String, titleFont: Font? = nil) -> some View {
    if let titleFont {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(titleFont).accessibilityAddTraits(.isHeader)
            Text(description).hostFont(HostStyle.TextStyle.secondary).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).accessibilityLabel(description)
        }
    }
}

extension View {
    /// The glass card that groups a Settings page's rows (#143).
    func settingsCard(cornerRadius: CGFloat = 18) -> some View {
        modifier(SettingsCardModifier(cornerRadius: cornerRadius))
    }
}

struct SettingsCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 18
    @Environment(\.settingsStage) private var stage

    /// The boards' card: white at 74% over the stage blurred by 30 and
    /// saturated, a top highlight, a hairline ring and a soft shadow.
    func body(content: Content) -> some View {
        content.background {
            StageGlass(stageSize: stage.size, cornerRadius: cornerRadius, veil: 0.74, blur: 30, saturation: 1.7,
                       soft: stage.soft)
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(HostStyle.increaseContrast ? Color.primary.opacity(0.4) : SwiftUIHostStyle.Chrome.line(0.06),
                                      lineWidth: 0.5)
                }
                .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.14), radius: 16, y: 12)
        }
    }
}

/// The small-caps label above a group of cards on a Settings page.
struct SettingsSectionLabel: View {
    let title: String
    var body: some View {
        Text(title).panelSectionLabel()
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The wallpaper every Settings page sits on: a soft blue gradient with
/// blurred light, the Host canvas's desktop, in Light and Dark.
struct SettingsStage: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    var soft = false

    var body: some View {
        GeometryReader { proxy in
            // The Menu and Appearance stage flows; the content pages' stays.
            if !soft {
                FlowingStage(size: proxy.size, dark: colorScheme == .dark)
            } else if let image = SettingsStagePainter.image(size: proxy.size, scale: displayScale, dark: colorScheme == .dark,
                                                             soft: soft) {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// Glass on the Settings stage, as the boards draw it with
/// `backdrop-filter: blur() saturate()` under a white veil: the stage
/// itself, blurred and saturated, cut to the shape, under the veil. Only
/// the stage lies behind these panels, so drawing it again is exact.
struct StageGlass: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    let stageSize: CGSize
    /// The coordinate space the glass is placed in, and where the stage's
    /// top-left corner is in it.
    var space: String = StageGlass.space
    var stageOrigin: CGPoint = .zero
    let cornerRadius: CGFloat
    let veil: Double
    var blur: CGFloat = 40
    var saturation: Double = 1.8
    var soft = false

    var body: some View {
        GeometryReader { proxy in
            let placed = proxy.frame(in: .named(space))
            let frame = placed.offsetBy(dx: -stageOrigin.x, dy: -stageOrigin.y)
            ZStack(alignment: .topLeading) {
                if HostStyle.reduceTransparency {
                    Color(nsColor: HostStyle.opaqueLight)
                } else {
                    if !soft {
                        FlowingStage(size: stageSize, dark: colorScheme == .dark, blur: blur, saturation: saturation)
                            .offset(x: -frame.minX, y: -frame.minY)
                    } else if let image = SettingsStagePainter.image(size: stageSize, scale: displayScale, dark: colorScheme == .dark,
                                                                     soft: soft, blur: blur, saturation: saturation) {
                        Image(decorative: image, scale: displayScale)
                            .resizable()
                            .frame(width: stageSize.width, height: stageSize.height)
                            .offset(x: -frame.minX, y: -frame.minY)
                    }
                    SwiftUIHostStyle.Chrome.glass(veil)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            // The stage image is as large as the stage; clipping hides the
            // rest but does not stop it taking clicks meant for the controls
            // laid out before this glass.
            .allowsHitTesting(false)
            .overlay {
                // The boards' inset top highlight.
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [SwiftUIHostStyle.Chrome.highlight, .clear],
                                                 startPoint: .top, endPoint: .init(x: 0.5, y: 0.05)), lineWidth: 1)
            }
        }
    }

    static let space = "settings-stage"
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// A short state beside a setting's title: green when it is in place,
/// orange when it needs the user, grey otherwise. Colour adds to the words.
struct SwiftUISettingsStatusPill: View {
    enum Tone { case neutral, good, attention }
    let text: String
    var tone: Tone = .neutral

    /// The boards' state pill: 20 high, green for Granted, a quiet grey
    /// otherwise, orange when the user is needed.
    var body: some View {
        let foreground: Color = switch tone {
        case .good: SwiftUIHostStyle.dynamic(light: 0x12733A, dark: 0x5FD38A)
        case .attention: SwiftUIHostStyle.dynamic(light: 0x9A4A00, dark: 0xFFB45C)
        case .neutral: SwiftUIHostStyle.Chrome.secondary
        }
        let fill: Color = switch tone {
        case .good: Color(red: 30 / 255, green: 158 / 255, blue: 74 / 255).opacity(0.13)
        case .attention: Color(red: 217 / 255, green: 106 / 255, blue: 0).opacity(0.13)
        case .neutral: SwiftUIHostStyle.Chrome.well(0.07)
        }
        Text(text)
            .hostFont(size: 11, weight: .semibold)
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(fill))
    }
}
