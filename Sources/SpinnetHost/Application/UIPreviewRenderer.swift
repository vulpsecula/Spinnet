#if DEBUG
import AppKit
import SpinnetCore
import SpinnetWindowing

/// Renders Host-rendered surfaces to PNGs so their layout can be looked at
/// without clicking through the app. Debug builds only; `--render-ui <dir>`
/// writes the images and exits before the Host sets anything up. Each surface
/// is drawn from a real window, so the images show real controls.
@MainActor
enum UIPreviewRenderer {
    static func renderIfRequested() {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--render-ui"), arguments.count > flag + 1 else { return }
        let directory = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try renderPluginSettings(into: directory)
            FileHandle.standardError.write(Data("rendered into \(directory.path)\n".utf8))
        } catch {
            FileHandle.standardError.write(Data("render failed: \(error)\n".utf8))
            exit(1)
        }
        exit(0)
    }

    private static func previewManifest() throws -> PluginManifest {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try PluginManifestLoader.load(
            packageAt: root.appendingPathComponent("Tests/Fixtures/PluginSettingsPreview.spinnetplugin")
        ).manifest
    }

    private static func renderPluginSettings(into directory: URL) throws {
        let manifest = try previewManifest()
        let grants = PluginCapabilityGrantStore()
        let store = try PluginSettingsStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("SpinnetPreview-\(UUID().uuidString).json")
        )
        let model = PluginSettingsModel(
            manifest: manifest, store: store, credentialStore: InMemoryPluginCredentialStore(),
            approveConsent: { _, _ in },
            consent: { HTTPSEndpointConsent(manifest: manifest, settings: $0, grantStore: grants) },
            onSaved: {}
        )
        for choice in ["Google", "DeepL", "OpenAI"] { model.setChoice(choice, enabled: true, for: "sources") }
        let size = NSSize(width: 600, height: 760)
        let view = PluginSettingsPageView(model: model)
        try render(view, size: size, to: directory.appendingPathComponent("plugin-settings.png"))
    }

    private static func render(_ view: PluginSettingsPageView, size: NSSize, to url: URL) throws {
        _ = NSApplication.shared
        let bounds = NSRect(origin: .zero, size: size)
        let window = HostWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let root = HostView()
        root.frame = bounds
        window.contentView = root
        root.effectiveAppearance.performAsCurrentDrawingAppearance {
            root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        }
        root.addSubview(view)
        let width = size.width - 24
        view.frame = NSRect(x: 12, y: 12, width: width, height: view.contentHeight(forWidth: width))
        root.layoutSubtreeIfNeeded()

        let scale = 2
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ) else {
            throw ConfigurationError.persistence("could not allocate a bitmap for \(url.lastPathComponent)")
        }
        bitmap.size = size
        root.cacheDisplay(in: bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw ConfigurationError.persistence("could not render \(url.lastPathComponent)")
        }
        try png.write(to: url)
    }
}
#endif
