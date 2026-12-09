import Observation

/// Registration outcome of the global hotkey. A conflict is invisible from
/// the menu bar alone, so Settings surfaces it next to the recorder.
@Observable
final class HotkeyStatus {
    /// `nil` when the current shortcut is registered and working.
    var registrationError: String?
}