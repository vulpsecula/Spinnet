import AppKit
import SpinnetCore

final class MarketplaceRowView: LibraryRowCardView {
    init(plugin: PublishedPlugin, state: PluginRepositoryModel.InstallState, isBusy: Bool, install: @escaping () -> Void) {
        let puzzle = PluginLibraryGlyphView(.puzzlePiece, size: 26, color: .controlAccentColor)
        let title = PluginLibraryLine([
            HostLabel.library(plugin.releaseTitle, size: 13.5, weight: .semibold, lines: 1),
            HostLabel.library(plugin.version, size: 12, weight: .medium, color: HostStyle.Chrome.tertiary)
        ], spacing: 6)
        title.compressedChild = 0
        let identifier = HostLabel.library(plugin.id.rawValue, size: 12, color: HostStyle.Chrome.secondary, lines: 1)
        identifier.truncationMode = .middle
        let labels = PluginLibraryStack()
        var rows: [NSView] = [title, identifier]
        if case .failed(let message) = state {
            rows.append(HostLabel.library(message, size: 11.5, color: .systemOrange))
        }
        labels.insets.right = 18
        labels.setViews(rows, spacing: 1)

        let trailing: NSView
        switch state {
        case .installed:
            let green = HostStyle.rgb(0x1E9E4A)
            trailing = PluginLibraryLine([PluginLibraryGlyphView(.checkCircle, size: 14, color: green),
                                          HostLabel.library(localized("Installed"), size: 12, weight: .semibold, color: green)],
                                         spacing: 4)
        case .downloading:
            trailing = PluginLibraryProgressIndicator(label: localized("Installing \(plugin.releaseTitle)"))
        case .awaitingReview:
            trailing = HostLabel.library(localized("Waiting for review"), size: 12, color: HostStyle.Chrome.secondary)
        case .available, .failed:
            let prominent = state == .available
            let ink = prominent ? NSColor.white : HostStyle.Chrome.label
            let capsule = PluginLibraryCapsule([
                PluginLibraryGlyphView(.downloadSimple, size: 13, color: ink),
                HostLabel.library(prominent ? localized("Install") : localized("Retry"),
                                  size: 12, weight: .semibold, color: ink, lines: 1)
            ], padding: 12, height: 28)
            capsule.roundsScaledContentDown = true
            capsule.border = { .clear }
            if prominent {
                capsule.gloss = true
                capsule.fill = { let colors = HostStyle.accentGradient; return (colors.top, colors.bottom) }
                capsule.shadowTint = { HostStyle.faded(HostStyle.accentShadow, 0.30) }
                capsule.radius = 1.5
            } else {
                capsule.fill = { (HostStyle.Chrome.well(0.08), nil) }
            }
            let button = PluginLibraryButton(title: localized("Install \(plugin.releaseTitle)"), content: capsule, action: install)
            button.isEnabled = !isBusy
            capsule.alphaValue = isBusy ? 0.45 : 1
            trailing = button
        }
        let content = PluginLibraryLine([PluginLibraryFixedFrame(puzzle, width: 30, height: 30), labels, trailing],
                                        spacing: 12, flexible: 1)
        content.insets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 10)
        if case .failed = state { content.roundsCenterDown = [trailing] }
        content.minimumHeight = 56
        super.init(content: content, label: plugin.releaseTitle)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}
