import Foundation

/// Single source of truth for the marketing version.
///
/// `scripts/build-dmg.sh` reads `current` into the app bundle's Info.plist.
/// The release workflow rewrites `current` from the git tag (`v1.2.3` →
/// `1.2.3`) before `swift build`, so the binary, the bundle, and the GitHub
/// release cannot drift apart.
public enum AppVersion {
    public static let current = "1.3.6"

    /// Strips one leading "v" or "V" so tags and bare versions compare the same.
    public static func normalized(_ version: String) -> String {
        guard let first = version.first, first == "v" || first == "V" else { return version }
        return String(version.dropFirst())
    }

    /// `true` when `remote` is strictly newer than `current`.
    /// Missing components compare as 0 (`1.3` equals `1.3.0`).
    /// Components that are not integers are ignored.
    public static func isNewer(remote: String, current: String) -> Bool {
        let r = normalized(remote).split(separator: ".").compactMap { Int($0) }
        let c = normalized(current).split(separator: ".").compactMap { Int($0) }
        for i in 0..<max(r.count, c.count) {
            let rv = i < r.count ? r[i] : 0
            let cv = i < c.count ? c[i] : 0
            if rv > cv { return true }
            if rv < cv { return false }
        }
        return false
    }

    /// GitHub tag compared against the version compiled into this build.
    public static func isNewerRelease(remoteTag: String, current: String = AppVersion.current) -> Bool {
        isNewer(remote: remoteTag, current: current)
    }
}
