# Security

ClipHistory stores clipboard history on the local Mac. The history file is AES-256-GCM encrypted. The key is in the login Keychain and is not written into the repository, the DMG, or the history file.

The app does not run an analytics SDK. If Check for Updates is on (the default), launch sends one request to the public GitHub Releases API for this repository. That request does not include clipboard contents. Turn the check off in Settings to skip it.

## Reporting a vulnerability

Please report privately:

[Open a GitHub Security Advisory](https://github.com/weiykong/ClipHistory/security/advisories/new)

Include what you observed, the ClipHistory version (Settings header), and the macOS version. Do not include clipboard contents, the Keychain key, or a copy of `history.json.enc` unless the maintainer asks for a specific sample and you are comfortable sharing it.

Please do not open a public issue or pull request for an unfixed vulnerability.

## What this is not

The DMG is ad-hoc signed. Gatekeeper will warn on first launch until the quarantine attribute is cleared, as the README describes. That is a distribution limit, not a secret. Fixing it needs an Apple Developer ID certificate, which this project does not have. A report that restates that warning does not need a private advisory.

## Scope

In scope: history encryption, Keychain handling, clipboard filtering (concealed, transient, and auto-generated items), excluded apps, and the update check accidentally sending clipboard data.

Out of scope: phishing pages that imitate the app, and issues that require a notarized signature to fix.
