import Foundation

/// These bounds are a published contract: change
/// `PluginAPI/reference/host-services.md` with them.
public enum ClipboardHistoryBudgets {

    public static let maximumCopiesPerPage = 50

    public static let maximumPageBytes = 512 * 1024

    public static let maximumContentChunkBytes = 196_608

    /// One byte past a full chunk, which distinguishes a capped prefix from a
    /// complete short payload without a second read.
    public static var contentChunkLookaheadBytes: Int { maximumContentChunkBytes + 1 }

    public static let plainTextPreviewBytes = 2_048

    public static let richTextPreviewBytes = 8_192

    public static func previewBytes(for type: ClipboardContent.ContentType) -> Int {
        type == .richText ? richTextPreviewBytes : plainTextPreviewBytes
    }

    public static let maximumPreviewCharacters = 2_048

    public static let maximumThumbnailBytes = 32_768

    public static let thumbnailMaxPixelSize = 128

    public static let maximumThumbnailSourceBytes = 20 * 1_024 * 1_024

    public static let maximumThumbnailSourcePixels = 40_000_000

    public static let maximumThumbnailSourceEdge = 20_000

    public static let retentionDayOptions = [1, 7, 30]

    public static let defaultRetentionDays = 7

    public static let samplingInterval: TimeInterval = 0.5

    /// How often kept copies are checked for expiry while nothing is collected.
    public static let expiryInterval: TimeInterval = 60
}
