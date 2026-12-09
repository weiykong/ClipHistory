import Foundation

/// Storage caps for captured images, and the pure decisions around them.
///
/// ClipHistory stores full-resolution image data so pasting from history does
/// not degrade quality, but unbounded originals would bloat the history file.
/// These limits keep stored images bounded while covering typical captures
/// (Retina screenshots, phone photos, browser images) at full quality.
public enum ImageDataPolicy {
    /// Maximum byte size of a single stored image.
    public static let maxStoredBytes = 5 * 1024 * 1024
    /// Maximum pixels on the longest side of a stored image.
    public static let maxStoredPixelsPerSide = 4096
    /// Longest side of the small PNG used for popup rows.
    public static let thumbnailMaxSide: CGFloat = 480

    /// Parses width and height from a PNG's IHDR chunk without decoding the
    /// image. Returns nil when the data is not a PNG or is too short to hold
    /// a valid header.
    public static func pngPixelSize(_ data: Data) -> (width: Int, height: Int)? {
        // PNG layout: 8-byte signature, 4-byte chunk length, "IHDR", then
        // width and height as big-endian UInt32.
        guard data.count >= 24,
              data[0] == 0x89, data[1] == 0x50, data[2] == 0x4E, data[3] == 0x47,
              data[4] == 0x0D, data[5] == 0x0A, data[6] == 0x1A, data[7] == 0x0A,
              data[12] == 0x49, data[13] == 0x48,  // "I" "H"
              data[14] == 0x44, data[15] == 0x52   // "D" "R"
        else { return nil }

        func be32(_ offset: Int) -> UInt32 {
            UInt32(data[offset]) << 24 | UInt32(data[offset + 1]) << 16
                | UInt32(data[offset + 2]) << 8 | UInt32(data[offset + 3])
        }
        let width  = be32(16)
        let height = be32(20)
        guard width > 0, height > 0 else { return nil }
        return (Int(width), Int(height))
    }

    /// True when PNG bytes can be stored untouched: within both the byte and
    /// the pixel caps.
    public static func canStoreAsIs(_ png: Data) -> Bool {
        guard png.count <= maxStoredBytes,
              let size = pngPixelSize(png) else { return false }
        return max(size.width, size.height) <= maxStoredPixelsPerSide
    }

    /// Scale factor that brings a pixel size within `maxStoredPixelsPerSide`
    /// (1.0 when no downscale is needed).
    public static func downscaleFactor(width: Int, height: Int) -> CGFloat {
        let longest = max(width, height)
        guard longest > maxStoredPixelsPerSide else { return 1 }
        return CGFloat(maxStoredPixelsPerSide) / CGFloat(longest)
    }
}