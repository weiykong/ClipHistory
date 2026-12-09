# Changelog

Notable changes to ClipHistory, newest first. The release workflow copies the matching section into the GitHub Release notes. Dates are the tag dates.

## [1.3.6] - 2026-12-09

Quality and correctness release. Images are stored and pasted at full resolution, re-copying no longer stacks duplicates, and hotkey conflicts are no longer silent. The on-disk history format is unchanged; histories saved by older releases still open, with images pasting at their stored quality.

### Changed

- Images are stored at full resolution, capped at 4096 px on the longest side and 5 MB per clip, instead of a 480 px thumbnail. Pasting an image from history no longer downscales it. The popup row uses a small derived thumbnail, and histories saved by older releases still open and paste at their stored quality.
- Re-copying a clip that is already in history moves the existing entry to the top instead of adding a duplicate. Text and images both dedupe; the entry keeps its id and pin state, and its timestamp and source app refresh to the latest copy.

### Fixed

- A copy made in another app within half a second of pasting from history is no longer swallowed. Paste suppression now matches the exact pasteboard `changeCount` produced by ClipHistory's own write, instead of skipping whichever poll happened to come next.

### Added

- A conflicting global shortcut no longer fails silently. If another app owns the popup shortcut, or the keyboard handler cannot be installed, Settings → Shortcut shows a warning with the registration error instead of only a console log.

## [1.3.5] - 2026-12-02

Maintenance release. The on-disk history format is unchanged, so existing `history.json.enc` files still open.

### Fixed

- Settings hotkey recorder arms only after a click. The first click no longer cancels recording, and the shortcut is captured instead of beeping. Brought in from [#4](https://github.com/weiykong/ClipHistory/pull/4) (the fix was first reported in #3).
- Quitting flushes a pending history save. A copy made in the last second is no longer discarded, and a legacy plaintext migration deletes `history.json` only after the encrypted file is written.
- Max Items is one cap. Pinned clips are kept first; the oldest unpinned clips fill the remaining room. Pinned and unpinned lists are no longer capped separately.
- Apps on the exclusion list are ignored on the clipboard check at launch, not only after a later change.
- A failed Keychain write no longer encrypts history with a key that was never stored. A failed key read does not delete the existing key.
- The popup keyboard tap passes events through without an extra `CGEvent` retain.
- Docs, the GitHub Pages shortcut, and the macOS 26 checklist show the real default hotkey, ⌘⇧V. The code default has been Command-Shift-V since 1.0.0.

### Added

- Homebrew tap install (`brew tap weiykong/tap && brew install --cask cliphistory`) and a maintenance-status note.
- Optional expiry for unpinned clips (Settings → Delete Unpinned After). Off by default. Pinned clips are kept.
- Check for Updates setting. The launch-time GitHub request stays on unless you turn it off.
- `CHANGELOG.md`, `CONTRIBUTING.md`, `SECURITY.md`, and GitHub issue templates.
- Unit tests (`swift test`) for version comparison, pasteboard-type skipping, the history cap, excluded apps, Keychain write decisions, and hotkey-recorder arming. CI runs them on the macOS 15 runner (`macos-14` was retired). Actions are pinned to commit SHAs.
- One version constant, `AppVersion.current`. The DMG script and the release workflow both stamp it. The workflow writes the git tag into that constant before compiling.

## [1.3.4] - 2026-06-24

### Added

- On launch, check GitHub releases and show an update banner in the popup.
- Settings header shows the app version.

## [1.3.3] - 2026-06-24

### Added

- Remember Position. Reopen the popup on the previous row instead of jumping to the top.

### Fixed

- Reopening the popup no longer animates a scroll to the top.

## [1.3.2] - 2026-06-12

### Changed

- Encrypt and write history off the main thread so a large history does not hitch the popup.
- Row highlight uses a short ease instead of a spring, so it keeps up when the pointer moves across rows.

### Fixed

- If macOS disables the keyboard event tap after a timeout (common after sleep), the tap re-enables itself instead of leaving the popup without keyboard control for the rest of the session.

### Docs

- First-launch Gatekeeper instructions use `xattr -d com.apple.quarantine`.

## [1.3.1] - 2026-06-05

### Changed

- Popup rows show the source app icon, a frosted background, and the source app name.

### Fixed

- When a copy carries both text and an image (Excel and other spreadsheets), history keeps the text so the paste stays editable.

## [1.3.0] - 2026-06-04

### Changed

- Popup and Settings use the lighter material, rounded type, and larger corner radii.
- Clear History in the popup header, with a confirmation.
- Delete a single clip from its row.
- Close control and the old monogram removed from the popup. Esc and clicking outside still dismiss it.

## [1.2.0] - 2026-06-02

### Added

- History on disk is AES-256-GCM encrypted. The key is created on first launch and stored in the Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
- Existing plaintext `history.json` is migrated to `history.json.enc`.
- Items marked `org.nspasteboard.ConcealedType` (password managers and similar) are not recorded.
- Saves are debounced to about a second. Decoded images are cached and dropped when the clip is trimmed.
- Default history length raised from 15 to 50.

## [1.1.1] - 2026-06-02

### Fixed

- Moving the pointer onto the popup as it opens no longer changes the selection until the pointer actually moves.
- Keyboard scrolling no longer forces the selected row to the center.

### Docs

- README and landing page rewritten with real screenshots and an install path.

## [1.1.0] - 2026-05-31

### Added

- GitHub Actions workflow that builds on macOS, and a tag workflow that builds the DMG and publishes a release.

## [1.0.0] - 2026-05-31

### Added

- Menu-bar clipboard history for text and images, with search, pin, hide-images, source-app icons, per-app exclusions, and Launch at Login.
- Global hotkey. The code default is ⌘⇧V, customisable in Settings.
- Popup at the cursor that pastes back with Return. Esc or a click outside dismisses it.
- History stored under `~/Library/Application Support/ClipHistory/`.
- First-launch onboarding and an ad-hoc-signed DMG. macOS 14 or later.
