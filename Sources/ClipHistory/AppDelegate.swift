import AppKit
import Carbon.HIToolbox
import ClipHistoryCore
import SwiftUI

private func clipHistoryHotkeyHandler(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData else { return noErr }

    let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
    delegate.showPopupFromHotkey()
    return noErr
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {

    // MARK: - Core objects

    private var settings:       AppSettings!
    private var store:          ClipboardStore!
    private var popup:          PopupWindowController!
    private var updateChecker:  UpdateChecker!

    // MARK: - UI

    private var statusItem:       NSStatusItem?
    private var hotkeyHintItem:   NSMenuItem?   // updated live when hotkey changes
    private var settingsWindow:   NSWindow?
    private var onboardingWindow: NSWindow?
    private var onboardingDelegate = OnboardingWindowDelegate()

    /// Hotkey registration outcome, shown in Settings → Shortcut.
    let hotkeyStatus = HotkeyStatus()

    // MARK: - Background work

    private var hotkeyRef:          EventHotKeyRef?
    private var eventHandlerRef:     EventHandlerRef?
    private var clipboardTimer:      Timer?
    private var lastFrontmostSource: SourceApp?   // updated on every app-switch

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        settings      = AppSettings()
        store         = ClipboardStore(maxCount: settings.maxItems,
                                       expiryDays: settings.historyExpiryDays)
        updateChecker = UpdateChecker()
        popup         = PopupWindowController(store: store, settings: settings, updateChecker: updateChecker)

        // Wire setting-change callbacks
        settings.onHotkeyChanged   = { [weak self] _ in self?.reRegisterHotkey() }
        settings.onMaxItemsChanged = { [weak self] n  in self?.store.updateMaxCount(n) }
        settings.onHistoryExpiryChanged = { [weak self] days in
            self?.store.updateExpiryDays(days)
        }
        settings.onCheckForUpdatesEnabled = { [weak self] in
            self?.updateChecker.checkForUpdate()
        }

        setupMenuBar()
        startFrontmostAppTracking()
        startClipboardMonitoring()
        requestAccessibilityAndRegisterHotkey()
        showOnboardingIfNeeded()

        if settings.checkForUpdates {
            updateChecker.checkForUpdate()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Flush before tearing the timer down so a copy inside the debounce
        // window is encrypted to disk instead of discarded with the process.
        store?.saveImmediately()
        clipboardTimer?.invalidate()
        unregisterHotkey()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    // MARK: - Menu bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem?.button?.image = .clipHistoryMenuBar()

        let menu = NSMenu()
        menu.delegate = self

        let hint = NSMenuItem(title: hintTitle, action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)
        hotkeyHintItem = hint

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Settings…",
                                action: #selector(openSettings),
                                keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit",
                                action: #selector(quit),
                                keyEquivalent: "q"))
        statusItem?.menu = menu
    }

    /// Refresh the hint line right before the menu opens (hotkey might have changed)
    func menuWillOpen(_ menu: NSMenu) {
        hotkeyHintItem?.title = hintTitle
    }

    private var hintTitle: String { "ClipHistory  —  \(settings.hotkey.displayString) to open" }

    // MARK: - Settings window

    @objc private func openSettings() {
        if let win = settingsWindow, win.isVisible {
            win.makeKeyAndOrderFront(nil)
            NSRunningApplication.current.activate()
            return
        }

        let view       = SettingsView(settings: settings, store: store, hotkeyStatus: hotkeyStatus,
                                     onReopenOnboarding: { [weak self] in
                                         self?.settingsWindow?.orderOut(nil)
                                         UserDefaults.standard.removeObject(forKey: Self.onboardingDoneKey)
                                         self?.showOnboarding()
                                     })
        let controller = NSHostingController(rootView: view)
        let win        = NSWindow(contentViewController: controller)
        win.title                = "ClipHistory Settings"
        win.styleMask            = NSWindow.StyleMask([.titled, .closable])
        win.isReleasedWhenClosed = false
        win.center()
        settingsWindow = win

        win.makeKeyAndOrderFront(NSApp)
        NSRunningApplication.current.activate()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: - Onboarding

    private static let onboardingDoneKey = "onboardingComplete"

    private func showOnboardingIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.onboardingDoneKey) else { return }
        showOnboarding()
    }

    func showOnboarding() {
        if let existing = onboardingWindow, existing.isVisible {
            existing.makeKeyAndOrderFront(nil)
            NSRunningApplication.current.activate()
            return
        }

        let view = OnboardingView(settings: settings) { [weak self] in
            self?.dismissOnboarding()
        }
        let controller = NSHostingController(rootView: view)
        let win = NSWindow(contentViewController: controller)
        win.title                = "ClipHistory Setup"
        win.styleMask            = [.titled, .closable]
        win.isReleasedWhenClosed = false
        win.center()
        onboardingWindow = win

        // Use a delegate to catch the window's close button as well
        onboardingDelegate.onClose = { [weak self] in self?.dismissOnboarding() }
        win.delegate = onboardingDelegate

        win.makeKeyAndOrderFront(nil)
        NSRunningApplication.current.activate()
    }

    private func dismissOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.onboardingDoneKey)
        onboardingWindow?.close()
        onboardingWindow = nil
    }

    // MARK: - Source-app tracking

    private func startFrontmostAppTracking() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(frontmostAppDidChange),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        updateFrontmostSource()   // capture the app that's active right now
    }

    @objc private func frontmostAppDidChange(_ note: Notification) {
        updateFrontmostSource()
    }

    private func updateFrontmostSource() {
        guard let app  = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier,
              let name = app.localizedName
        else { return }
        lastFrontmostSource = SourceApp(bundleID: app.bundleIdentifier ?? "", name: name)
    }

    // MARK: - Clipboard polling

    private func startClipboardMonitoring() {
        // The clipboard may already hold something copied from an excluded app.
        recordClipboardIfAllowed()

        var lastCount = NSPasteboard.general.changeCount
        clipboardTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            let count = NSPasteboard.general.changeCount
            guard count != lastCount else { return }
            lastCount = count
            self?.recordClipboardIfAllowed()
        }
    }

    private func recordClipboardIfAllowed() {
        let source = lastFrontmostSource
        guard ClipboardCapture.shouldRecord(
            sourceBundleID: source?.bundleID,
            excludedBundleIDs: settings.excludedBundleIDs
        ) else { return }
        store.pollClipboard(source: source)
    }

    // MARK: - Global hotkey

    private func requestAccessibilityAndRegisterHotkey() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(opts)
        reRegisterHotkey()
    }

    private func reRegisterHotkey() {
        guard installHotkeyHandlerIfNeeded() else { return }
        unregisterHotkey()

        let hotkeyID = EventHotKeyID(signature: Self.hotkeySignature, id: Self.hotkeyID)
        let status = RegisterEventHotKey(
            UInt32(settings.hotkey.keyCode),
            settings.hotkey.carbonModifierFlags,
            hotkeyID,
            GetApplicationEventTarget(),
            0,
            &hotkeyRef
        )

        if status != noErr {
            NSLog("ClipHistory failed to register hotkey: \(status)")
            hotkeyStatus.registrationError = Self.registrationErrorMessage(for: status)
        } else {
            hotkeyStatus.registrationError = nil
        }
    }

    /// Carbon publishes no named "hotkey already registered" error, so the
    /// likeliest cause — another app owns the combination — goes in the
    /// message, with the raw status code for anyone debugging.
    private static func registrationErrorMessage(for status: OSStatus) -> String {
        if status == paramErr {
            return "That shortcut could not be registered (invalid key or modifier, error \(status)). Try a different combination."
        }
        return "This shortcut could not be registered — another app may already use it, so the popup will not open (error \(status)). Pick a different combination."
    }

    fileprivate func showPopupFromHotkey() {
        DispatchQueue.main.async { [weak self] in
            self?.popup.show(near: NSEvent.mouseLocation)
        }
    }

    @discardableResult
    private func installHotkeyHandlerIfNeeded() -> Bool {
        guard eventHandlerRef == nil else { return true }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            clipHistoryHotkeyHandler,
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )

        if status != noErr {
            NSLog("ClipHistory failed to install hotkey handler: \(status)")
            hotkeyStatus.registrationError = "ClipHistory could not install its keyboard handler (error \(status)); the shortcut will not work."
            return false
        }
        return true
    }

    private func unregisterHotkey() {
        if let hotkeyRef {
            UnregisterEventHotKey(hotkeyRef)
            self.hotkeyRef = nil
        }
    }

    private static let hotkeySignature: OSType = 0x43484B59 // "CHKY"
    private static let hotkeyID: UInt32 = 1
}

// MARK: - Onboarding window delegate

/// Thin NSWindowDelegate that fires a closure when the window is about to close.
/// Used so the "× close" button marks onboarding complete just like "Get Started".
final class OnboardingWindowDelegate: NSObject, NSWindowDelegate {
    var onClose: () -> Void = {}
    func windowWillClose(_ notification: Notification) { onClose() }
}

// MARK: -

private extension HotkeyShortcut {
    var carbonModifierFlags: UInt32 {
        var flags: UInt32 = 0
        let modifiers = modifierFlags

        if modifiers.contains(.command) { flags |= UInt32(cmdKey) }
        if modifiers.contains(.option)  { flags |= UInt32(optionKey) }
        if modifiers.contains(.control) { flags |= UInt32(controlKey) }
        if modifiers.contains(.shift)   { flags |= UInt32(shiftKey) }

        return flags
    }
}
