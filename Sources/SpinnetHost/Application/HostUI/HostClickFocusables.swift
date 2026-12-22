import AppKit
import SpinnetWindowing

// The views that take keyboard focus when clicked (`HostClickFocus`): their
// keys follow the click. Every other control keeps focus where it was, so a
// click leaves no focus ring.
extension RadialMenuView: HostClickFocusable {}
extension ShortcutPartCaptureView: HostClickFocusable {}
extension MouseButtonCaptureView: HostClickFocusable {}
extension KeyboardShortcutCaptureView: HostClickFocusable {}
extension OpenMenuPanelView: HostClickFocusable {}
extension ClipboardHistoryDetailContentView: HostClickFocusable {}
extension HostConfirmationOverlayView: HostClickFocusable {}
