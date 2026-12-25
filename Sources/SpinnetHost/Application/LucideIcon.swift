import AppKit
import os

/// The Host's functional icons (controls, states, window chrome) in Lucide,
/// as the Host and Settings boards draw them; Plugin Icons keep SF Symbols,
/// the App's own icon or a package picture. Each icon is Lucide 1.8.0's own
/// SVG paths on its 24-unit grid, under the ISC licence (Lucide-LICENSE.txt),
/// and is drawn as lines, so one line width covers every icon.
struct LucideIcon: Hashable {
    /// Lucide's own name.
    let name: String
    private let paths: [String]
    private(set) var isSolid = false

    init(_ name: String, _ paths: String...) { self.init(name: name, paths: paths) }

    init(name: String, paths: [String]) {
        self.name = name
        self.paths = paths
    }

    /// The icon with its first path filled and the others cut out of it, for
    /// a state. Lucide has no solid icons of its own.
    var solid: LucideIcon {
        var icon = self
        icon.isSolid = true
        return icon
    }

    static func == (a: LucideIcon, b: LucideIcon) -> Bool { a.name == b.name && a.isSolid == b.isSolid }

    func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(isSolid)
    }

    // Names follow Lucide's own. `github` is from Lucide 0.x: 1.0 dropped logos.
    static let appWindow = LucideIcon("app-window", "M4 4h16a2 2 0 0 1 2 2v12a2 2 0 0 1 -2 2h-16a2 2 0 0 1 -2 -2v-12a2 2 0 0 1 2 -2Z", "M10 4v4", "M2 8h20", "M6 4v4")
    static let arrowLeftRight = LucideIcon("arrow-left-right", "M8 3 4 7l4 4", "M4 7h16", "m16 21 4-4-4-4", "M20 17H4")
    static let ban = LucideIcon("ban", "M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z", "M4.929 4.929 19.07 19.071")
    static let batteryFull = LucideIcon("battery-full", "M10 10v4", "M14 10v4", "M22 14v-4", "M6 10v4", "M4 6h12a2 2 0 0 1 2 2v8a2 2 0 0 1 -2 2h-12a2 2 0 0 1 -2 -2v-8a2 2 0 0 1 2 -2Z")
    static let briefcase = LucideIcon("briefcase", "M16 20V4a2 2 0 0 0-2-2h-4a2 2 0 0 0-2 2v16", "M4 6h16a2 2 0 0 1 2 2v10a2 2 0 0 1 -2 2h-16a2 2 0 0 1 -2 -2v-10a2 2 0 0 1 2 -2Z")
    static let brushCleaning = LucideIcon("brush-cleaning", "m16 22-1-4", "M19 14a1 1 0 0 0 1-1v-1a2 2 0 0 0-2-2h-3a1 1 0 0 1-1-1V4a2 2 0 0 0-4 0v5a1 1 0 0 1-1 1H6a2 2 0 0 0-2 2v1a1 1 0 0 0 1 1", "M19 14H5l-1.973 6.767A1 1 0 0 0 4 22h16a1 1 0 0 0 .973-1.233z", "m8 22 1-4")
    static let chartPie = LucideIcon("chart-pie", "M21 12c.552 0 1.005-.449.95-.998a10 10 0 0 0-8.953-8.951c-.55-.055-.998.398-.998.95v8a1 1 0 0 0 1 1z", "M21.21 15.89A10 10 0 1 1 8 2.83")
    static let check = LucideIcon("check", "M20 6 9 17l-5-5")
    static let chevronDown = LucideIcon("chevron-down", "m6 9 6 6 6-6")
    static let chevronLeft = LucideIcon("chevron-left", "m15 18-6-6 6-6")
    static let chevronRight = LucideIcon("chevron-right", "m9 18 6-6-6-6")
    static let chevronsUpDown = LucideIcon("chevrons-up-down", "m7 15 5 5 5-5", "m7 9 5-5 5 5")
    static let circle = LucideIcon("circle", "M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z")
    static let circleAlert = LucideIcon("circle-alert", "M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z", "M12 8L12 12", "M12 16L12.01 16")
    static let circleArrowUp = LucideIcon("circle-arrow-up", "M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z", "m16 12-4-4-4 4", "M12 16V8")
    static let circleCheck = LucideIcon("circle-check", "M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z", "m9 12 2 2 4-4")
    static let circleDashed = LucideIcon("circle-dashed", "M10.1 2.182a10 10 0 0 1 3.8 0", "M13.9 21.818a10 10 0 0 1-3.8 0", "M17.609 3.721a10 10 0 0 1 2.69 2.7", "M2.182 13.9a10 10 0 0 1 0-3.8", "M20.279 17.609a10 10 0 0 1-2.7 2.69", "M21.818 10.1a10 10 0 0 1 0 3.8", "M3.721 6.391a10 10 0 0 1 2.7-2.69", "M6.391 20.279a10 10 0 0 1-2.69-2.7")
    static let circleEllipsis = LucideIcon("circle-ellipsis", "M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z", "M17 12h.01", "M12 12h.01", "M7 12h.01")
    static let circleX = LucideIcon("circle-x", "M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z", "m15 9-6 6", "m9 9 6 6")
    static let clipboardList = LucideIcon("clipboard-list", "M9 2h6a1 1 0 0 1 1 1v2a1 1 0 0 1 -1 1h-6a1 1 0 0 1 -1 -1v-2a1 1 0 0 1 1 -1Z", "M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2", "M12 11h4", "M12 16h4", "M8 11h.01", "M8 16h.01")
    static let clock = LucideIcon("clock", "M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z", "M12 6v6l4 2")
    static let code = LucideIcon("code", "m16 18 6-6-6-6", "m8 6-6 6 6 6")
    static let copy = LucideIcon("copy", "M10 8h10a2 2 0 0 1 2 2v10a2 2 0 0 1 -2 2h-10a2 2 0 0 1 -2 -2v-10a2 2 0 0 1 2 -2Z", "M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2")
    static let ellipsis = LucideIcon("ellipsis", "M11 12a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z", "M18 12a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z", "M4 12a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z")
    static let eraser = LucideIcon("eraser", "M21 21H8a2 2 0 0 1-1.42-.587l-3.994-3.999a2 2 0 0 1 0-2.828l10-10a2 2 0 0 1 2.829 0l5.999 6a2 2 0 0 1 0 2.828L12.834 21", "m5.082 11.09 8.828 8.828")
    static let eye = LucideIcon("eye", "M2.062 12.348a1 1 0 0 1 0-.696 10.75 10.75 0 0 1 19.876 0 1 1 0 0 1 0 .696 10.75 10.75 0 0 1-19.876 0", "M9 12a3 3 0 1 0 6 0a3 3 0 1 0 -6 0Z")
    static let filePlus = LucideIcon("file-plus", "M6 22a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h8a2.4 2.4 0 0 1 1.704.706l3.588 3.588A2.4 2.4 0 0 1 20 8v12a2 2 0 0 1-2 2z", "M14 2v5a1 1 0 0 0 1 1h5", "M9 15h6", "M12 18v-6")
    static let fileText = LucideIcon("file-text", "M6 22a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h8a2.4 2.4 0 0 1 1.704.706l3.588 3.588A2.4 2.4 0 0 1 20 8v12a2 2 0 0 1-2 2z", "M14 2v5a1 1 0 0 0 1 1h5", "M10 9H8", "M16 13H8", "M16 17H8")
    static let files = LucideIcon("files", "M15 2h-4a2 2 0 0 0-2 2v11a2 2 0 0 0 2 2h8a2 2 0 0 0 2-2V8", "M16.706 2.706A2.4 2.4 0 0 0 15 2v5a1 1 0 0 0 1 1h5a2.4 2.4 0 0 0-.706-1.706z", "M5 7a2 2 0 0 0-2 2v11a2 2 0 0 0 2 2h8a2 2 0 0 0 1.732-1")
    static let folder = LucideIcon("folder", "M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z")
    static let gauge = LucideIcon("gauge", "m12 14 4-4", "M3.34 19a10 10 0 1 1 17.32 0")
    static let github = LucideIcon("github", "M15 22v-4a4.8 4.8 0 0 0-1-3.5c3 0 6-2 6-5.5.08-1.25-.27-2.48-1-3.5.28-1.15.28-2.35 0-3.5 0 0-1 0-3 1.5-2.64-.5-5.36-.5-8 0C6 2 5 2 5 2c-.3 1.15-.3 2.35 0 3.5A5.403 5.403 0 0 0 4 9c0 3.5 3 5.5 6 5.5-.39.49-.68 1.05-.85 1.65-.17.6-.22 1.23-.15 1.85v4", "M9 18c-4.51 2-5-2-7-2")
    static let globe = LucideIcon("globe", "M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z", "M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20", "M2 12h20")
    static let gripVertical = LucideIcon("grip-vertical", "M8 12a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z", "M8 5a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z", "M8 19a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z", "M14 12a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z", "M14 5a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z", "M14 19a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z")
    static let hand = LucideIcon("hand", "M18 11V6a2 2 0 0 0-2-2a2 2 0 0 0-2 2", "M14 10V4a2 2 0 0 0-2-2a2 2 0 0 0-2 2v2", "M10 10.5V6a2 2 0 0 0-2-2a2 2 0 0 0-2 2v8", "M18 8a2 2 0 1 1 4 0v6a8 8 0 0 1-8 8h-2c-2.8 0-4.5-.86-5.99-2.34l-3.6-3.6a2 2 0 0 1 2.83-2.82L7 15")
    static let history = LucideIcon("history", "M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8", "M3 3v5h5", "M12 7v5l4 2")
    static let image = LucideIcon("image", "M5 3h14a2 2 0 0 1 2 2v14a2 2 0 0 1 -2 2h-14a2 2 0 0 1 -2 -2v-14a2 2 0 0 1 2 -2Z", "M7 9a2 2 0 1 0 4 0a2 2 0 1 0 -4 0Z", "m21 15-3.086-3.086a2 2 0 0 0-2.828 0L6 21")
    static let imageOff = LucideIcon("image-off", "M2 2L22 22", "M10.41 10.41a2 2 0 1 1-2.83-2.83", "M13.5 13.5L6 21", "M18 12L21 15", "M3.59 3.59A1.99 1.99 0 0 0 3 5v14a2 2 0 0 0 2 2h14c.55 0 1.052-.22 1.41-.59", "M21 15V5a2 2 0 0 0-2-2H9")
    static let info = LucideIcon("info", "M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z", "M12 16v-4", "M12 8h.01")
    static let keyboard = LucideIcon("keyboard", "M10 8h.01", "M12 12h.01", "M14 8h.01", "M16 12h.01", "M18 8h.01", "M6 8h.01", "M7 16h10", "M8 12h.01", "M4 4h16a2 2 0 0 1 2 2v12a2 2 0 0 1 -2 2h-16a2 2 0 0 1 -2 -2v-12a2 2 0 0 1 2 -2Z")
    static let layoutGrid = LucideIcon("layout-grid", "M4 3h5a1 1 0 0 1 1 1v5a1 1 0 0 1 -1 1h-5a1 1 0 0 1 -1 -1v-5a1 1 0 0 1 1 -1Z", "M15 3h5a1 1 0 0 1 1 1v5a1 1 0 0 1 -1 1h-5a1 1 0 0 1 -1 -1v-5a1 1 0 0 1 1 -1Z", "M15 14h5a1 1 0 0 1 1 1v5a1 1 0 0 1 -1 1h-5a1 1 0 0 1 -1 -1v-5a1 1 0 0 1 1 -1Z", "M4 14h5a1 1 0 0 1 1 1v5a1 1 0 0 1 -1 1h-5a1 1 0 0 1 -1 -1v-5a1 1 0 0 1 1 -1Z")
    static let link = LucideIcon("link", "M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71", "M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71")
    static let lock = LucideIcon("lock", "M5 11h14a2 2 0 0 1 2 2v7a2 2 0 0 1 -2 2h-14a2 2 0 0 1 -2 -2v-7a2 2 0 0 1 2 -2Z", "M7 11V7a5 5 0 0 1 10 0v4")
    static let minus = LucideIcon("minus", "M5 12h14")
    static let monitor = LucideIcon("monitor", "M4 3h16a2 2 0 0 1 2 2v10a2 2 0 0 1 -2 2h-16a2 2 0 0 1 -2 -2v-10a2 2 0 0 1 2 -2Z", "M8 21L16 21", "M12 17L12 21")
    static let mouse = LucideIcon("mouse", "M12 2h0a7 7 0 0 1 7 7v6a7 7 0 0 1 -7 7h-0a7 7 0 0 1 -7 -7v-6a7 7 0 0 1 7 -7Z", "M12 6v4")
    static let paintbrush = LucideIcon("paintbrush", "m14.622 17.897-10.68-2.913", "M18.376 2.622a1 1 0 1 1 3.002 3.002L17.36 9.643a.5.5 0 0 0 0 .707l.944.944a2.41 2.41 0 0 1 0 3.408l-.944.944a.5.5 0 0 1-.707 0L8.354 7.348a.5.5 0 0 1 0-.707l.944-.944a2.41 2.41 0 0 1 3.408 0l.944.944a.5.5 0 0 0 .707 0z", "M9 8c-1.804 2.71-3.97 3.46-6.583 3.948a.507.507 0 0 0-.302.819l7.32 8.883a1 1 0 0 0 1.185.204C12.735 20.405 16 16.792 16 15")
    static let pencil = LucideIcon("pencil", "M21.174 6.812a1 1 0 0 0-3.986-3.987L3.842 16.174a2 2 0 0 0-.5.83l-1.321 4.352a.5.5 0 0 0 .623.622l4.353-1.32a2 2 0 0 0 .83-.497z", "m15 5 4 4")
    static let pin = LucideIcon("pin", "M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1z", "M12 17v5")
    static let plus = LucideIcon("plus", "M5 12h14", "M12 5v14")
    static let power = LucideIcon("power", "M12 2v10", "M18.4 6.6a9 9 0 1 1-12.77.04")
    static let puzzle = LucideIcon("puzzle", "M15.39 4.39a1 1 0 0 0 1.68-.474 2.5 2.5 0 1 1 3.014 3.015 1 1 0 0 0-.474 1.68l1.683 1.682a2.414 2.414 0 0 1 0 3.414L19.61 15.39a1 1 0 0 1-1.68-.474 2.5 2.5 0 1 0-3.014 3.015 1 1 0 0 1 .474 1.68l-1.683 1.682a2.414 2.414 0 0 1-3.414 0L8.61 19.61a1 1 0 0 0-1.68.474 2.5 2.5 0 1 1-3.014-3.015 1 1 0 0 0 .474-1.68l-1.683-1.682a2.414 2.414 0 0 1 0-3.414L4.39 8.61a1 1 0 0 1 1.68.474 2.5 2.5 0 1 0 3.014-3.015 1 1 0 0 1-.474-1.68l1.683-1.682a2.414 2.414 0 0 1 3.414 0z")
    static let redo2 = LucideIcon("redo-2", "m15 14 5-5-5-5", "M20 9H9.5A5.5 5.5 0 0 0 4 14.5A5.5 5.5 0 0 0 9.5 20H13")
    static let refreshCw = LucideIcon("refresh-cw", "M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8", "M21 3v5h-5", "M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16", "M8 16H3v5")
    static let rotateCcw = LucideIcon("rotate-ccw", "M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8", "M3 3v5h5")
    static let rotateCw = LucideIcon("rotate-cw", "M21 12a9 9 0 1 1-9-9c2.52 0 4.93 1 6.74 2.74L21 8", "M21 3v5h-5")
    static let scan = LucideIcon("scan", "M3 7V5a2 2 0 0 1 2-2h2", "M17 3h2a2 2 0 0 1 2 2v2", "M21 17v2a2 2 0 0 1-2 2h-2", "M7 21H5a2 2 0 0 1-2-2v-2")
    static let search = LucideIcon("search", "m21 21-4.34-4.34", "M3 11a8 8 0 1 0 16 0a8 8 0 1 0 -16 0Z")
    static let settings = LucideIcon("settings", "M9.671 4.136a2.34 2.34 0 0 1 4.659 0 2.34 2.34 0 0 0 3.319 1.915 2.34 2.34 0 0 1 2.33 4.033 2.34 2.34 0 0 0 0 3.831 2.34 2.34 0 0 1-2.33 4.033 2.34 2.34 0 0 0-3.319 1.915 2.34 2.34 0 0 1-4.659 0 2.34 2.34 0 0 0-3.32-1.915 2.34 2.34 0 0 1-2.33-4.033 2.34 2.34 0 0 0 0-3.831A2.34 2.34 0 0 1 6.35 6.051a2.34 2.34 0 0 0 3.319-1.915", "M9 12a3 3 0 1 0 6 0a3 3 0 1 0 -6 0Z")
    static let shieldCheck = LucideIcon("shield-check", "M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z", "m9 12 2 2 4-4")
    static let sparkle = LucideIcon("sparkle", "M11.017 2.814a1 1 0 0 1 1.966 0l1.051 5.558a2 2 0 0 0 1.594 1.594l5.558 1.051a1 1 0 0 1 0 1.966l-5.558 1.051a2 2 0 0 0-1.594 1.594l-1.051 5.558a1 1 0 0 1-1.966 0l-1.051-5.558a2 2 0 0 0-1.594-1.594l-5.558-1.051a1 1 0 0 1 0-1.966l5.558-1.051a2 2 0 0 0 1.594-1.594z")
    static let textCursor = LucideIcon("text-cursor", "M17 22h-1a4 4 0 0 1-4-4V6a4 4 0 0 1 4-4h1", "M7 22h1a4 4 0 0 0 4-4v-1", "M7 2h1a4 4 0 0 1 4 4v1")
    static let trash2 = LucideIcon("trash-2", "M10 11v6", "M14 11v6", "M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6", "M3 6h18", "M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2")
    static let triangleAlert = LucideIcon("triangle-alert", "m21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3", "M12 9v4", "M12 17h.01")
    static let type = LucideIcon("type", "M12 4v16", "M4 7V5a1 1 0 0 1 1-1h14a1 1 0 0 1 1 1v2", "M9 20h6")
    static let undo2 = LucideIcon("undo-2", "M9 14 4 9l5-5", "M4 9h10.5a5.5 5.5 0 0 1 5.5 5.5a5.5 5.5 0 0 1-5.5 5.5H11")
    static let wifi = LucideIcon("wifi", "M12 20h.01", "M2 8.82a15 15 0 0 1 20 0", "M5 12.859a10 10 0 0 1 14 0", "M8.5 16.429a5 5 0 0 1 7 0")
    static let x = LucideIcon("x", "M18 6 6 18", "m6 6 12 12")

    /// The units Lucide draws on, and the width of its lines there. 1.75
    /// weighs the same as 13-point text beside a 16-point icon.
    private static let grid: CGFloat = 24
    static let lineWidth: CGFloat = 1.75

    /// The icon as Lucide draws it at `size`, y up, nil when a path cannot be
    /// read; the middle of its grid is at `size / 2`. `part` moves each path.
    func outline(size: CGFloat, part: (CGRect) -> CGAffineTransform = { _ in .identity }) -> CGPath? {
        let scale = size / Self.grid
        var toPoints = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: 0, ty: size)
        var lines: [CGPath] = []
        for text in paths {
            guard let line = SVGPath.path(text)?.copy(using: &toPoints) else { return nil }
            var move = part(line.boundingBoxOfPath)
            lines.append(line.copy(using: &move) ?? line)
        }
        func stroke(_ line: CGPath) -> CGPath {
            line.copy(strokingWithWidth: Self.lineWidth * scale, lineCap: .round, lineJoin: .round, miterLimit: 1)
        }
        guard isSolid, let body = lines.first else {
            let strokes = CGMutablePath()
            lines.forEach { strokes.addPath(stroke($0)) }
            return strokes
        }
        return lines.dropFirst().reduce(body.union(stroke(body))) { shape, line in
            let box = line.boundingBoxOfPath
            return body.contains(CGPoint(x: box.midX, y: box.midY)) ? shape.subtracting(stroke(line)) : shape.union(stroke(line))
        }
    }

    /// Icons made of the same part repeated: their parts must fall on the same
    /// fraction of a pixel, or one dot looks bolder than the next.
    private static let repeated: Set<LucideIcon> = [chevronsUpDown, ellipsis, circleEllipsis, gripVertical]

    /// An icon ready to fill, its middle at the origin.
    private struct Shape {
        let path: CGPath
        /// From the middle of the grid to the middle of the shape.
        let offset: CGPoint
    }

    private struct ShapeKey: Hashable {
        let icon: LucideIcon
        let size: CGFloat
        let scale: CGFloat
    }

    /// Outlining an icon takes longer than drawing it, so shapes are kept.
    private static let shapes = OSAllocatedUnfairLock<[ShapeKey: Shape]>(initialState: [:])

    private func shape(size: CGFloat, scale: CGFloat) -> Shape? {
        let isRepeated = Self.repeated.contains(self)
        let key = ShapeKey(icon: self, size: size, scale: isRepeated ? scale : 1)
        if let shape = Self.shapes.withLock({ $0[key] }) { return shape }
        let middle = size / 2
        // Each repeated part a whole number of pixels from the middle.
        let outline = isRepeated ? outline(size: size) { box in
            CGAffineTransform(translationX: ((box.midX - middle) * scale).rounded() / scale - (box.midX - middle),
                              y: ((box.midY - middle) * scale).rounded() / scale - (box.midY - middle))
        } : outline(size: size)
        guard let outline else { return nil }
        let box = outline.boundingBoxOfPath
        let centre = isRepeated ? CGPoint(x: middle, y: middle) : CGPoint(x: box.midX, y: box.midY)
        var toOrigin = CGAffineTransform(translationX: -centre.x, y: -centre.y)
        let shape = Shape(path: outline.copy(using: &toOrigin) ?? outline,
                          offset: CGPoint(x: centre.x - middle, y: centre.y - middle))
        Self.shapes.withLock {
            if $0.count >= 512 { $0.removeAll() }
            $0[key] = shape
        }
        return shape
    }

    /// Draws the icon around `centre`. The middle of its outline falls on a
    /// pixel's edge or a pixel's middle, so both halves of a symmetric icon
    /// soften alike.
    func draw(at centre: CGPoint, size: CGFloat, color: NSColor, in context: CGContext) {
        let toDevice = context.userSpaceToDeviceSpaceTransform
        let scale = max(hypot(toDevice.a, toDevice.b), 0.01)
        guard let shape = shape(size: size, scale: scale) else { return }
        var middle = CGPoint(x: centre.x + shape.offset.x, y: centre.y + shape.offset.y).applying(toDevice)
        middle.x = (middle.x * 2).rounded() / 2
        middle.y = (middle.y * 2).rounded() / 2
        middle = middle.applying(toDevice.inverted())
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: middle.x, y: middle.y)
        context.setFillColor(color.cgColor)
        context.addPath(shape.path)
        context.fillPath()
    }

    /// The icon as an image of `size` points, tinted with `color` (a
    /// template image when `color` is nil), for AppKit views.
    func image(size: CGFloat, color: NSColor? = nil) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(at: CGPoint(x: rect.midX, y: rect.midY), size: size, color: color ?? .black, in: context)
            return true
        }
        image.isTemplate = color == nil
        return image
    }
}
