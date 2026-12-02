# Contributing to ClipHistory

ClipHistory is a small macOS menu-bar app and is in maintenance mode. Bug fixes and small hardening changes are welcome. Please open an issue before starting a large change so we can agree it belongs in this app.

## Requirements

- macOS 14 Sonoma or later
- Xcode Command Line Tools (`xcode-select --install`), or a full Xcode. CI uses the macOS 15 runner and its default Xcode 16 toolchain. The package still declares Swift tools 5.9 and macOS 14.

## Build and test

```bash
git clone https://github.com/weiykong/ClipHistory.git
cd ClipHistory
swift test
swift build
bash scripts/build-dmg.sh   # dist/ClipHistory.dmg, ad-hoc signed
```

`swift test` runs the `ClipHistoryCore` unit tests (version comparison, pasteboard skipping, history limits, hotkey-recorder arming, Keychain write decisions). The app target needs AppKit, so CI runs on `macos-14`.

There is no dependency manager beyond Swift Package Manager, and no third-party packages. Please keep it that way.

## Version and changelog

The marketing version lives in one place: `AppVersion.current` in `Sources/ClipHistoryCore/AppVersion.swift`.

When cutting a release:

1. Set `AppVersion.current` to the new version.
2. Update the matching assertion in `Tests/ClipHistoryTests/AppVersionTests.swift`.
3. Add a `## [x.y.z] - YYYY-MM-DD` section at the top of `CHANGELOG.md`.
4. Tag `vx.y.z` and push the tag. The release workflow writes that tag into `AppVersion.current` before compiling, stamps the same string into `Info.plist`, and uses the changelog section as the GitHub Release notes.

Do not publish a tag from a pull request unless the maintainer asked you to.

## Pull requests

- One topic per pull request when you can. A maintenance batch can be one PR with separate commits.
- Say how you tested. `swift test` and `swift build` are the minimum. UI changes (hotkey recorder, popup, Settings) also need a manual pass on a Mac; say what you could not run.
- Do not add notarization, a Developer ID signature, or analytics.

## Reporting issues

Use the bug or feature template. Include the macOS version and the ClipHistory version from Settings.

For vulnerabilities, follow [SECURITY.md](SECURITY.md). Do not file those as public issues.
