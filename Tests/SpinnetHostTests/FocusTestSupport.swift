import AppKit
import XCTest
@testable import SpinnetHost

extension XCTestCase {
    /// How keyboard focus shows in the Host (DESIGN.md, "Fields"), for every
    /// control in `surface`, which is in a window. Pictures never show the
    /// system's ring, as their windows are not key, so this checks the cause:
    /// - A control that takes a ring draws it in its own shape. Without a
    ///   system bezel, macOS would ring the text's or title's rectangle inside
    ///   the box the Host draws.
    /// - A field that takes none shows the caret alone: nothing drawn around
    ///   it has the accent's colour either.
    @MainActor
    func assertFocusFitsEachControl(in surface: NSView, _ name: String) throws {
        let window = try XCTUnwrap(surface.window, name)
        func views(_ view: NSView) -> [NSView] { view.isHidden ? [] : [view] + view.subviews.flatMap(views) }
        for control in views(surface).compactMap({ $0 as? NSControl }) {
            let field = (control as? NSTextField).flatMap { $0.isEditable ? $0 : nil }
            guard field != nil || control is NSButton else { continue }
            if let field { XCTAssertTrue(window.makeFirstResponder(field), "\(name): \(type(of: field))") }
            defer { if field != nil { window.makeFirstResponder(nil) } }
            let kind = "\(name): \(type(of: control)) \(control.accessibilityLabel() ?? "")"
            if control.focusRingType != .none {
                XCTAssertTrue(control.hasSystemBezel || control.drawsItsOwnRing, "\(kind) has the system's ring around "
                              + "its text. Make a search or entry field a HostPlainTextField; draw the ring of a box in the box's shape")
            } else if let field, !field.isInPluginField {
                XCTAssertFalse(try hasAccentAround(field, in: surface), "\(kind) has a coloured border. The caret shows where typing goes")
            }
        }
    }

    /// Whether the accent's colour is drawn both above and below the middle of
    /// `field`, as a border around it is. Only one of them is a neighbour.
    @MainActor
    private func hasAccentAround(_ field: NSView, in surface: NSView) throws -> Bool {
        surface.layoutSubtreeIfNeeded()
        surface.displayIfNeeded()
        let picture = try render(surface)
        var accent: NSColor?
        surface.effectiveAppearance.performAsCurrentDrawingAppearance { accent = HostStyle.accent.usingColorSpace(.sRGB) }
        let hue = try XCTUnwrap(accent).hueComponent
        let frame = field.convert(field.bounds, to: surface)
        let top = surface.isFlipped ? frame.minY : surface.bounds.height - frame.maxY
        let scale = CGFloat(picture.pixelsWide) / surface.bounds.width
        func isTinted(_ rows: ClosedRange<CGFloat>) -> Bool {
            stride(from: rows.lowerBound, through: rows.upperBound, by: 1 / scale).contains { y in
                guard y >= 0, y < surface.bounds.height,
                      let color = picture.colorAt(x: Int(frame.midX * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) else { return false }
                return color.alphaComponent > 0.1 && color.saturationComponent > 0.2 && abs(color.hueComponent - hue) < 0.06
            }
        }
        return isTinted(top - 14...top - 0.5) && isTinted(top + frame.height + 0.5...top + frame.height + 14)
    }
}

@MainActor
private extension NSControl {
    var hasSystemBezel: Bool {
        switch self {
        case let field as NSTextField: return field.isBezeled || field.isBordered
        case let button as NSButton: return button.isBordered || button.isSystemCheckbox
        default: return true
        }
    }

    /// Whether the control or its cell says what shape the ring has.
    var drawsItsOwnRing: Bool {
        Self.overrides(self, #selector(NSView.drawFocusRingMask))
            || Self.overrides(cell, #selector(NSCell.drawFocusRingMask(withFrame:in:)))
    }

    /// A checkbox or radio button that macOS draws, and whose mark it rings.
    var isSystemCheckbox: Bool {
        guard let cell = cell as? NSButtonCell else { return false }
        return cell.showsStateBy == .contentsCellMask && cell.imagePosition == .imageLeading
            && !Self.overrides(self, #selector(NSView.draw(_:)))
            && !Self.overrides(cell, #selector(NSCell.draw(withFrame:in:)))
    }

    /// Whether the Host's method stands in for the one AppKit's class has.
    static func overrides(_ object: AnyObject?, _ selector: Selector) -> Bool {
        guard let object, let method = class_getMethodImplementation(type(of: object), selector),
              let image = image(of: method) else { return false }
        return !image.contains("/AppKit.framework/")
    }

    /// The file `method` was built into.
    private static func image(of method: IMP) -> String? {
        var info = Dl_info()
        guard dladdr(unsafeBitCast(method, to: UnsafeRawPointer.self), &info) != 0 else { return nil }
        return info.dli_fname.map { String(cString: $0) }
    }
}

@MainActor
private extension NSView {
    /// A Plugin View's own fields follow the Plugin UI boards, whose box has
    /// a ring of its own.
    var isInPluginField: Bool {
        sequence(first: self as NSView, next: \.superview).contains {
            $0 is PluginViewTextFieldBoxView || $0 is PageFieldBoxComponentView
        }
    }
}
