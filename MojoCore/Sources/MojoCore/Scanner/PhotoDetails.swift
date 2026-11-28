import Foundation
import ImageIO

/// When a photo was taken and with which camera, from the file's own
/// details (T19). Read only: ImageIO reads the header and never writes.
/// Online-only iCloud files never get here, because they stay (Rules).
public struct PhotoDetails: Hashable, Sendable {
    public var taken: Date?
    public var camera: String?

    public init(taken: Date? = nil, camera: String? = nil) {
        self.taken = taken
        self.camera = camera
    }

    /// nil when the file has no readable details.
    public static func read(_ url: URL) -> PhotoDetails? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any]
        else { return nil }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let text = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (tiff?[kCGImagePropertyTIFFDateTime] as? String)
        let model = (tiff?[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let details = PhotoDetails(taken: text.flatMap(Self.parse), camera: (model?.isEmpty == false) ? model : nil)
        return details.taken == nil && details.camera == nil ? nil : details
    }

    /// EXIF dates look like "2026:11:28 14:03:00", in the camera's local time.
    static func parse(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }
}

/// How the Images folder is split, if at all. Off by default.
public enum ImageSubfolders: String, Codable, CaseIterable, Sendable {
    case off, byMonth, byCamera
}
