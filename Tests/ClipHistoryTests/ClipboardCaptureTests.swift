import ClipHistoryCore
import XCTest

final class ClipboardCaptureTests: XCTestCase {
    func testExcludedBundleIsSkipped() {
        let excluded: Set<String> = ["com.example.Secret"]
        XCTAssertFalse(ClipboardCapture.shouldRecord(
            sourceBundleID: "com.example.Secret",
            excludedBundleIDs: excluded
        ))
        XCTAssertTrue(ClipboardCapture.shouldRecord(
            sourceBundleID: "com.apple.TextEdit",
            excludedBundleIDs: excluded
        ))
    }

    func testMissingBundleIDIsRecorded() {
        let excluded: Set<String> = ["com.example.Secret", ""]
        XCTAssertTrue(ClipboardCapture.shouldRecord(sourceBundleID: nil, excludedBundleIDs: excluded))
        XCTAssertTrue(ClipboardCapture.shouldRecord(sourceBundleID: "", excludedBundleIDs: excluded))
    }
}
