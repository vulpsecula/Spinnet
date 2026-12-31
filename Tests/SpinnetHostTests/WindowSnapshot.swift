import AppKit
import ScreenCaptureKit
import VideoToolbox
import XCTest

@MainActor
enum WindowSnapshot {
    static func capture(_ window: NSWindow, over backdrop: NSWindow? = nil, systemShadow: Bool = false) throws -> CGImage {
        let front = try WindowFrame().capture(window, systemShadow: systemShadow)
        let back = try backdrop.map { try WindowFrame().capture($0, systemShadow: false) }
        let canvas = back ?? front
        let context = try XCTUnwrap(CGContext(data: nil, width: canvas.width, height: canvas.height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let bounds = CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height)
        if let back, let backdrop {
            // Composite only the two test windows, even if another App covers them.
            context.draw(back, in: bounds)
            context.scaleBy(x: bounds.width / backdrop.frame.width, y: bounds.height / backdrop.frame.height)
            context.draw(front, in: window.frame.offsetBy(dx: -backdrop.frame.minX, dy: -backdrop.frame.minY))
        } else {
            context.draw(front, in: bounds)
        }
        return try XCTUnwrap(context.makeImage())
    }
}

// SCScreenshotManager can fail with -3811 for a window beyond the displays.
// A desktop-independent stream can deliver its first frame there.
private final class WindowFrame: NSObject, SCStreamOutput {
    private enum CaptureError: Error { case permissionRequired, frameTimedOut }

    private let ready = XCTestExpectation(description: "Window server frame")
    private var result: Result<CMSampleBuffer, Error>?

    @MainActor
    func capture(_ source: NSWindow, systemShadow: Bool) throws -> CGImage {
        let id = try XCTUnwrap(CGWindowID(exactly: source.windowNumber))
        var stream: SCStream?
        let start = Task { @MainActor in
            do {
                let content: SCShareableContent
                if #available(macOS 14.4, *) {
                    content = try await SCShareableContent.currentProcess
                } else {
                    // Never present a permission request from a test.
                    guard CGPreflightScreenCaptureAccess() else { throw CaptureError.permissionRequired }
                    content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                }
                try Task.checkCancellation()
                let window = try XCTUnwrap(content.windows.first { $0.windowID == id })
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let config = SCStreamConfiguration()
                config.showsCursor = false
                let pixelScale: CGFloat
                if #available(macOS 14, *) {
                    config.ignoreGlobalClipSingleWindow = true
                    config.ignoreShadowsSingleWindow = !systemShadow
                    config.shouldBeOpaque = false
                    // Forcing .best can temporarily increase the window's backing scale between captures.
                    pixelScale = CGFloat(filter.pointPixelScale)
                } else {
                    pixelScale = source.backingScaleFactor
                }
                if #available(macOS 14.2, *) { config.includeChildWindows = false }
                config.backgroundColor = CGColor.clear
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.colorSpaceName = source.colorSpace?.cgColorSpace?.name ?? CGColorSpace.sRGB
                // Without room for the shadow the server shrinks the entire window.
                let extra: CGFloat = systemShadow ? 128 : 0
                config.width = Int(ceil((source.frame.width + extra) * pixelScale))
                config.height = Int(ceil((source.frame.height + extra) * pixelScale))
                let capture = SCStream(filter: filter, configuration: config, delegate: nil)
                stream = capture
                try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
                try await capture.startCapture()
            } catch {
                finish(.failure(error))
            }
        }
        defer {
            start.cancel()
            stream?.stopCapture(completionHandler: nil)
        }
        guard XCTWaiter.wait(for: [ready], timeout: 5) == .completed else {
            throw CaptureError.frameTimedOut
        }
        let sample = try XCTUnwrap(result).get()
        let buffer = try XCTUnwrap(sample.imageBuffer)
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image)
        let frame = try XCTUnwrap(image)
        let info = try XCTUnwrap(Self.info(sample))
        let contentRect = try XCTUnwrap(info[.contentRect] as? NSDictionary)
        let rect = try XCTUnwrap(CGRect(dictionaryRepresentation: contentRect))
        let scale = try XCTUnwrap(info[.scaleFactor] as? CGFloat)
        return try XCTUnwrap(frame.cropping(to: rect.applying(CGAffineTransform(scaleX: scale, y: scale))))
    }

    private static func info(_ sample: CMSampleBuffer) -> [SCStreamFrameInfo: Any]? {
        (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard Self.info(sample)?[.status] as? Int == SCFrameStatus.complete.rawValue else { return }
        finish(.success(sample))
    }

    private func finish(_ value: Result<CMSampleBuffer, Error>) {
        guard result == nil else { return }
        result = value
        ready.fulfill()
    }
}
