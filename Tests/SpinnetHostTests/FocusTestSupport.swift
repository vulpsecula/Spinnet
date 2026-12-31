import AppKit
import XCTest
@testable import SpinnetHost

extension XCTestCase {
    @MainActor
    func assertFocusFitsEachControl(in surface: NSView, _ name: String) throws {
        XCTAssertEqual(try focusRingProblems(in: surface, name), [])
    }

    @MainActor
    func focusRingProblems(in surface: NSView, _ name: String) throws -> [String] {
        let window = try XCTUnwrap(surface.window, name)
        var problems: [String] = []
        func views(_ view: NSView) -> [NSView] { view.isHidden ? [] : [view] + view.subviews.flatMap(views) }
        for control in views(surface).compactMap({ $0 as? NSControl }) {
            let field = (control as? NSTextField).flatMap { $0.isEditable ? $0 : nil }
            guard field != nil || control is NSButton else { continue }
            if let field { XCTAssertTrue(window.makeFirstResponder(field), "\(name): \(type(of: field))") }
            defer { if field != nil { XCTAssertTrue(window.finishTestEditing()) } }
            let kind = "\(name): \(type(of: control)) \(control.accessibilityLabel() ?? "")"
            if control.focusRingType != .none {
                if !control.hasSystemBezel && !control.drawsItsOwnRing {
                    problems.append("\(kind) has the system's ring around its text. Use a HostPlainTextField "
                                    + "for search and entry fields. Draw a box's ring in its own shape.")
                }
            } else if let field, !field.isInPluginField, try hasAccentAround(field, in: surface) {
                problems.append("\(kind) has a coloured border. The caret shows where typing goes.")
            }
        }
        return problems
    }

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

    var drawsItsOwnRing: Bool {
        Self.overrides(self, #selector(NSView.drawFocusRingMask))
            || Self.overrides(cell, #selector(NSCell.drawFocusRingMask(withFrame:in:)))
    }

    var isSystemCheckbox: Bool {
        guard let cell = cell as? NSButtonCell else { return false }
        return cell.showsStateBy == .contentsCellMask && cell.imagePosition == .imageLeading
            && !Self.overrides(self, #selector(NSView.draw(_:)))
            && !Self.overrides(cell, #selector(NSCell.draw(withFrame:in:)))
    }

    static func overrides(_ object: AnyObject?, _ selector: Selector) -> Bool {
        guard let object else { return false }
        // Xcode's Main Thread Checker can replace AppKit implementations.
        // A subclass still inherits the same method until it overrides it.
        let concrete: AnyClass = type(of: object)
        var base: AnyClass = concrete
        let appKit = Bundle(for: NSControl.self)
        while Bundle(for: base) != appKit {
            guard let parent = class_getSuperclass(base) else { return false }
            base = parent
        }
        return class_getInstanceMethod(concrete, selector) != class_getInstanceMethod(base, selector)
    }
}

@MainActor
private extension NSView {
    var isInPluginField: Bool {
        sequence(first: self as NSView, next: \.superview).contains {
            $0 is PluginViewTextFieldBoxView || $0 is PageFieldBoxComponentView
        }
    }
}
