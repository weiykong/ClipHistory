import Foundation

/// When the settings hotkey field is listening for a shortcut.
///
/// AppKit makes the recorder the window's initial first responder as soon as
/// Settings opens. Arming inside `becomeFirstResponder` means recording is
/// already on before the user clicks, so the first click takes the stop path,
/// `keyDown` never runs, and the keystroke beeps. Clicks arm and disarm;
/// becoming first responder does not.
public struct HotkeyRecorderArming: Equatable {
    public private(set) var isRecording: Bool

    public init(isRecording: Bool = false) {
        self.isRecording = isRecording
    }

    /// Focus gained without a click. Must leave `isRecording` unchanged.
    public func becomeFirstResponder() {
        // Intentionally empty. See the type comment.
    }

    public mutating func resignFirstResponder() {
        isRecording = false
    }

    /// `true` → caller should make the view first responder and listen.
    /// `false` → caller should resign first responder.
    @discardableResult
    public mutating func mouseDown() -> Bool {
        if isRecording {
            isRecording = false
            return false
        }
        isRecording = true
        return true
    }
}
