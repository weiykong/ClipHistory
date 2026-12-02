import ClipHistoryCore
import XCTest

final class HotkeyRecorderArmingTests: XCTestCase {
    func testInitialFirstResponderDoesNotArm() {
        var arming = HotkeyRecorderArming()
        arming.becomeFirstResponder()
        XCTAssertFalse(arming.isRecording)
        // The first click starts recording. It must not take the stop branch.
        XCTAssertTrue(arming.mouseDown())
        XCTAssertTrue(arming.isRecording)
    }

    func testSecondClickStops() {
        var arming = HotkeyRecorderArming()
        XCTAssertTrue(arming.mouseDown())
        XCTAssertFalse(arming.mouseDown())
        XCTAssertFalse(arming.isRecording)
    }

    func testResignClearsRecording() {
        var arming = HotkeyRecorderArming(isRecording: true)
        arming.resignFirstResponder()
        XCTAssertFalse(arming.isRecording)
    }

    func testBecomeFirstResponderDoesNotClearAnExplicitRecording() {
        var arming = HotkeyRecorderArming()
        XCTAssertTrue(arming.mouseDown())
        arming.becomeFirstResponder()
        XCTAssertTrue(arming.isRecording, "focus after the click must not disarm the field")
    }
}
