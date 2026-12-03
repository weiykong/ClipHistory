import ClipHistoryCore
import XCTest

final class AppVersionTests: XCTestCase {
    func testCurrentVersionIsRelease() {
        XCTAssertEqual(AppVersion.current, "1.3.5")
        XCTAssertFalse(AppVersion.isNewerRelease(remoteTag: "v1.3.5"))
        XCTAssertFalse(AppVersion.isNewerRelease(remoteTag: "1.3.5"))
        XCTAssertTrue(AppVersion.isNewerRelease(remoteTag: "v1.3.6"))
        XCTAssertFalse(AppVersion.isNewerRelease(remoteTag: "v1.3.4"))
    }

    func testNumericComparison() {
        XCTAssertTrue(AppVersion.isNewer(remote: "1.3.5", current: "1.3.4"))
        XCTAssertFalse(AppVersion.isNewer(remote: "1.3.4", current: "1.3.5"))
        XCTAssertFalse(AppVersion.isNewer(remote: "1.3.4", current: "1.3.4"))
        XCTAssertTrue(AppVersion.isNewer(remote: "1.10", current: "1.9"))
        XCTAssertTrue(AppVersion.isNewer(remote: "2", current: "1.9.9"))
        XCTAssertFalse(AppVersion.isNewer(remote: "1.3", current: "1.3.0"))
        XCTAssertFalse(AppVersion.isNewer(remote: "1.3.0", current: "1.3"))
    }

    func testTagPrefixAndNonNumericComponents() {
        XCTAssertEqual(AppVersion.normalized("v1.2.3"), "1.2.3")
        XCTAssertEqual(AppVersion.normalized("V1.2.3"), "1.2.3")
        XCTAssertEqual(AppVersion.normalized("1.2.3"), "1.2.3")
        XCTAssertTrue(AppVersion.isNewer(remote: "v1.4.0", current: "1.3.5"))
        XCTAssertFalse(AppVersion.isNewer(remote: "V1.2.0", current: "1.3.5"))
        // "beta" is not an integer, so it is ignored and the versions tie.
        XCTAssertFalse(AppVersion.isNewer(remote: "1.3.beta", current: "1.3.0"))
        XCTAssertFalse(AppVersion.isNewer(remote: "", current: "1.3.5"))
    }
}
