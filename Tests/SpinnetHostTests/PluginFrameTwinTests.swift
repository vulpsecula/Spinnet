import AppKit
import XCTest
@testable import SpinnetHost

@MainActor
final class PluginFrameTwinTests: XCTestCase {
    func testTitleBar() throws {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: HostStyle.reduceMotionDefaultsKey)
        defer { defaults.set(previous, forKey: HostStyle.reduceMotionDefaultsKey) }
        defaults.set(true, forKey: HostStyle.reduceMotionDefaultsKey)
        for (subtitle, pinned, busy) in [(nil as String?, false, false), ("A subtitle", true, false),
                                         ("A subtitle", false, true), (nil, true, true)] {
            let detail = busy ? "Working" : nil
            let isBusy = busy && pinned
            try checkAppearance("page-title/\(subtitle != nil)/\(pinned)/\(busy)", width: 440) {
                let bar = PluginFrameTitleBarView()
                bar.update(title: "Plugin Page", subtitle: subtitle, isPinned: pinned,
                           togglePin: {}, close: {}, isBusy: isBusy, operationBusy: detail)
                return bar
            }
        }
    }

    func testErrorBanner() throws {
        for (guidance, repair) in [(nil as String?, nil as String?), (nil, "Repair"),
                                    ("Choose the App again to continue.", "Choose App")] {
            try checkAppearance("page-error/\(guidance != nil)/\(repair != nil)", width: 412) {
                let banner = PluginFrameErrorBannerView()
                banner.update(message: "The App could not be reached.", guidance: guidance, repairTitle: repair, repair: {})
                return banner
            }
        }
    }

    func testTargetLine() throws {
        try checkAppearance("page-target", width: 440) {
            let line = PluginFrameTargetLineView()
            line.update(text: "Inserts into Notes", app: nil)
            return line
        }
    }

    func testToast() throws {
        try checkAppearance("page-toast") {
            let view = PluginFrameToastView()
            view.update("Copied to the clipboard", animated: false)
            return view
        }
    }
}
