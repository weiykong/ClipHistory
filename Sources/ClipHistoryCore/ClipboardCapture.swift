import Foundation

/// Whether a clipboard change from `sourceBundleID` should be recorded.
public enum ClipboardCapture {
    public static func shouldRecord(sourceBundleID: String?, excludedBundleIDs: Set<String>) -> Bool {
        guard let sourceBundleID, !sourceBundleID.isEmpty else { return true }
        return !excludedBundleIDs.contains(sourceBundleID)
    }
}
