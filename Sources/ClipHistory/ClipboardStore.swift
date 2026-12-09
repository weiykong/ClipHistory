import AppKit
import ClipHistoryCore
import CryptoKit
import Observation
import Security

// MARK: - Source app

struct SourceApp: Codable, Equatable {
    let bundleID: String
    let name:     String

    var icon: NSImage? { SourceApp.cachedIcon(for: bundleID) }

    private static let cache = NSCache<NSString, NSImage>()

    private static func cachedIcon(for bundleID: String) -> NSImage? {
        if let hit = cache.object(forKey: bundleID as NSString) { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        cache.setObject(img, forKey: bundleID as NSString)
        return img
    }
}

// MARK: - Content kind

/// One stored image. `data` is what gets written back to the pasteboard on
/// paste (full resolution, within `ImageDataPolicy` caps). `thumbnail` is an
/// optional small PNG for the popup row; when nil it is derived from `data`
/// on first display.
struct StoredImage: Codable {
    let data:      Data
    let thumbnail: Data?

    init(data: Data, thumbnail: Data? = nil) {
        self.data      = data
        self.thumbnail = thumbnail
    }
}

extension StoredImage: Equatable {
    /// Two stored images are the same clip when their stored bytes match;
    /// the thumbnail is derived, never a separate identity.
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.data == rhs.data }
}

enum ClipContent: Equatable {
    case text(String)
    case image(StoredImage)
}

extension ClipContent: Codable {
    private enum CK: String, CodingKey { case type, text, imageData, imageThumbnail }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CK.self)
        switch self {
        case .text(let t):
            try c.encode("text",  forKey: .type)
            try c.encode(t,       forKey: .text)
        case .image(let img):
            try c.encode("image", forKey: .type)
            try c.encode(img.data,      forKey: .imageData)
            if let thumb = img.thumbnail {
                try c.encode(thumb, forKey: .imageThumbnail)
            }
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CK.self)
        switch try c.decode(String.self, forKey: .type) {
        case "text":
            self = .text(try c.decode(String.self, forKey: .text))
        case "image":
            // Older releases stored a ≤480 px thumbnail in `imageData`. Those
            // still decode; they simply paste at their stored quality.
            let data  = try c.decode(Data.self, forKey: .imageData)
            let thumb = try? c.decode(Data.self, forKey: .imageThumbnail)
            self = .image(StoredImage(data: data, thumbnail: thumb))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c,
                          debugDescription: "Unknown ClipContent type")
        }
    }
}

// MARK: - Clip item

struct ClipItem: Identifiable, Equatable {
    let id:        UUID
    let content:   ClipContent
    /// Refreshed to "now" when an identical clip is re-copied (see `add(_:)`).
    var date:      Date
    /// Refreshed to the most recent source when a clip is re-copied.
    var sourceApp: SourceApp?
    var pinned:    Bool

    init(content: ClipContent, date: Date = .now, sourceApp: SourceApp? = nil, pinned: Bool = false) {
        self.id        = UUID()
        self.content   = content
        self.date      = date
        self.sourceApp = sourceApp
        self.pinned    = pinned
    }

    var preview: String {
        switch content {
        case .text(let t): return t.trimmingCharacters(in: .whitespacesAndNewlines)
        case .image:       return "Image"
        }
    }

    var textContent: String? {
        if case .text(let t) = content { return t }
        return nil
    }

    var isImage: Bool {
        if case .image = content { return true }
        return false
    }
}

extension ClipItem: Codable {
    private enum CK: String, CodingKey { case id, content, date, sourceApp, text, pinned }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CK.self)
        try c.encode(id,        forKey: .id)
        try c.encode(content,   forKey: .content)
        try c.encode(date,      forKey: .date)
        try c.encodeIfPresent(sourceApp, forKey: .sourceApp)
        if pinned { try c.encode(true, forKey: .pinned) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CK.self)
        id        = try  c.decode(UUID.self,      forKey: .id)
        date      = try  c.decode(Date.self,      forKey: .date)
        sourceApp = try? c.decode(SourceApp.self, forKey: .sourceApp)
        pinned    = (try? c.decode(Bool.self,     forKey: .pinned)) ?? false

        if let cont = try? c.decode(ClipContent.self, forKey: .content) {
            content = cont
        } else if let text = try? c.decode(String.self, forKey: .text) {
            content = .text(text)
        } else {
            throw DecodingError.dataCorruptedError(forKey: .content, in: c,
                debugDescription: "ClipItem missing both 'content' and legacy 'text' key")
        }
    }
}

// MARK: - Store

@Observable
final class ClipboardStore {
    private(set) var items: [ClipItem] = []
    private var maxCount: Int
    /// `0` disables time-based expiry. Pinned items are never expired.
    private var expiryDays: Int

    /// The `changeCount` produced by ClipHistory's own paste write. A poll
    /// that sees exactly this count is our write echoing back, not a user
    /// copy. Keyed on the count instead of a "skip the next poll" flag, so a
    /// copy made in another app right after a paste is still recorded.
    private var selfWriteChangeCount: Int?

    func noteSelfWrite(changeCount: Int) {
        selfWriteChangeCount = changeCount
    }

    // Decoded-image cache — avoids re-inflating PNG bytes on every render pass.
    // Keyed by item UUID so entries are automatically orphaned when items are evicted.
    private let imageCache = NSCache<NSUUID, NSImage>()

    private let saveURL: URL = {
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClipHistory", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json.enc")
    }()

    // AES-GCM key stored in the Keychain — never written to disk in plaintext.
    // Nil when the key could not be read or stored. History is then kept in
    // memory only, and the existing file is left untouched.
    private let encryptionKey: SymmetricKey?

    // Pending save work item — cancelled and rescheduled on each write so
    // rapid clipboard bursts collapse into a single disk write.
    private var pendingSave: DispatchWorkItem?

    init(maxCount: Int = 50, expiryDays: Int = 0) {
        self.maxCount      = maxCount
        self.expiryDays    = max(0, expiryDays)
        self.encryptionKey = ClipboardStore.loadOrCreateKey()
        imageCache.countLimit = max(maxCount, 1)
        load()
    }

    // MARK: - Image cache

    func cachedImage(for item: ClipItem) -> NSImage? {
        let key = item.id as NSUUID
        if let hit = imageCache.object(forKey: key) { return hit }
        guard case .image(let stored) = item.content,
              let decoded = NSImage(data: stored.thumbnail ?? stored.data) else { return nil }
        // Cache a small copy: a 4096 px original must never sit decoded in
        // memory next to every other row. Rows draw at 48×32 pt, so 480 px
        // is already generous.
        let image = decoded.downscaledCopy(maxSide: ImageDataPolicy.thumbnailMaxSide) ?? decoded
        imageCache.setObject(image, forKey: key)
        return image
    }

    // MARK: - Public API

    func pollClipboard(source: SourceApp? = nil) {
        let pb = NSPasteboard.general

        // Our own paste write echoes back as a pasteboard change; skip it
        // (see noteSelfWrite). Everything else — including a copy made in
        // another app a moment after the paste — is recorded.
        if let selfWrite = selfWriteChangeCount, pb.changeCount == selfWrite { return }

        // Skip concealed, transient, and auto-generated items (password
        // managers, drag-and-drop, and content the user did not copy).
        let typeNames = pb.types?.map(\.rawValue) ?? []
        if PasteboardPrivacy.shouldIgnore(typeNames) { return }

        // ── 1. File URLs from Finder ──────────────────────────────────────────
        let imageExts: Set<String> = ["jpg","jpeg","png","gif","tiff","tif",
                                      "webp","heic","bmp","avif"]
        if let urls = pb.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            for url in urls where imageExts.contains(url.pathExtension.lowercased()) {
                if let img = NSImage(contentsOf: url), let stored = storedImage(from: img) {
                    add(ClipItem(content: .image(stored), sourceApp: source))
                    return
                }
            }
            return
        }

        // ── 2. Direct image data ──────────────────────────────────────────────
        // Skip if the pasteboard also carries text — apps like Excel write both
        // a bitmap preview and structured text/CSV simultaneously. Preferring
        // text means cell content stays editable when pasted into a text editor.
        let pasteboardHasText = pb.string(forType: .string)
            .map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
        if !pasteboardHasText {
            // Fast path: the pasteboard already carries PNG bytes within the
            // storage caps — screenshots and browsers usually do. Store the
            // original untouched: no decode, no re-encode. The row thumbnail
            // is derived lazily on first display.
            if let png = pb.data(forType: .png), ImageDataPolicy.canStoreAsIs(png) {
                add(ClipItem(content: .image(StoredImage(data: png)), sourceApp: source))
                return
            }
            // Otherwise decode whatever representation the app provided and
            // re-encode within the caps.
            if let imgs = pb.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
               let img  = imgs.first(where: { $0.isValid }),
               let stored = storedImage(from: img) {
                add(ClipItem(content: .image(stored), sourceApp: source))
                return
            }
        }

        // ── 3. Text ───────────────────────────────────────────────────────────
        // Dedupe lives in add(_:) so re-copies anywhere in the list move the
        // existing clip to the top instead of stacking duplicates.
        guard let text = pb.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }
        add(ClipItem(content: .text(text), sourceApp: source))
    }

    func clearAll() {
        items = []
        imageCache.removeAllObjects()
        flushSave()
    }

    func updateMaxCount(_ n: Int) {
        maxCount = n
        imageCache.countLimit = max(n, 1)
        applyRetention()
        scheduleSave()
    }

    func updateExpiryDays(_ days: Int) {
        expiryDays = max(0, days)
        applyRetention()
        scheduleSave()
    }

    func togglePin(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].pinned.toggle()
        applyRetention()
        scheduleSave()
    }

    func remove(id: UUID) {
        if let idx = items.firstIndex(where: { $0.id == id }) {
            items.remove(at: idx)
            imageCache.removeObject(forKey: id as NSUUID)
            scheduleSave()
        }
    }

    func filtered(query: String, showImages: Bool = true) -> [ClipItem] {
        var result = items
        if !showImages { result = result.filter { !$0.isImage } }
        guard !query.isEmpty else { return result }
        return result.filter {
            $0.preview.localizedCaseInsensitiveContains(query) ||
            ($0.sourceApp?.name.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    // MARK: - Private helpers

    private func add(_ item: ClipItem) {
        // Re-copying content that is already stored moves the existing clip
        // to the top instead of inserting a duplicate. The item keeps its id
        // (so its image-cache entry stays valid) and its pin state; the
        // timestamp and source app are refreshed to this copy.
        if let idx = items.firstIndex(where: { $0.content == item.content }) {
            items[idx].date      = item.date
            items[idx].sourceApp = item.sourceApp
            let existing = items.remove(at: idx)
            items.insert(existing, at: 0)
            scheduleSave()
            return
        }
        items.insert(item, at: 0)
        applyRetention()
        scheduleSave()
    }

    /// Re-encode a decoded image within the storage caps: pixels are brought
    /// under `maxStoredPixelsPerSide` first, then the PNG is shrunk further
    /// until it fits the byte cap. Returns nil only when the image cannot be
    /// encoded at all.
    private func storedImage(from img: NSImage) -> StoredImage? {
        let dims = img.pixelDimensions
        guard dims.width > 0, dims.height > 0 else { return nil }
        let longest = max(dims.width, dims.height)
        var scale = ImageDataPolicy.downscaleFactor(width: dims.width, height: dims.height)
        for _ in 0..<6 {
            let side = max(1, Int(CGFloat(longest) * scale))
            guard let data = img.pngData(maxSide: CGFloat(side)) else { return nil }
            if data.count <= ImageDataPolicy.maxStoredBytes {
                return StoredImage(data: data)
            }
            scale *= 0.7
        }
        NSLog("ClipHistory: image exceeded \\(ImageDataPolicy.maxStoredBytes) bytes after shrinking; not stored")
        return nil
    }

    /// Single cap of `maxCount`. Pins are kept first; oldest unpinned clips
    /// fill any remaining room and are the ones expiry removes.
    private func applyRetention() {
        let kept = HistoryRetention.limiting(
            items,
            maxCount: maxCount,
            expiryDays: expiryDays,
            isPinned: { $0.pinned },
            date: { $0.date }
        )
        let keptIDs = Set(kept.map(\.id))
        for item in items where !keptIDs.contains(item.id) {
            imageCache.removeObject(forKey: item.id as NSUUID)
        }
        items = kept
    }

    // MARK: - Debounced save

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushSave() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    /// Writes the current history before the process exits. The debounced
    /// `scheduleSave` waits a second, which drops a copy made just before Quit.
    @discardableResult
    func saveImmediately() -> Bool {
        pendingSave?.cancel()
        pendingSave = nil
        guard let key = encryptionKey else { return false }
        guard let plain = try? JSONEncoder().encode(items) else { return false }
        let url = saveURL
        var ok = false
        // sync so terminate cannot return while the write is still queued.
        ClipboardStore.saveQueue.sync {
            ok = ClipboardStore.writeEncrypted(plain, key: key, to: url)
        }
        return ok
    }

    private func flushSave() {
        pendingSave = nil
        // Snapshot on the main thread, then encrypt + write off it so a large
        // history never hitches the popup mid-animation.
        guard let key = encryptionKey else { return }
        guard let plain = try? JSONEncoder().encode(items) else { return }
        let url = saveURL
        ClipboardStore.saveQueue.async {
            _ = ClipboardStore.writeEncrypted(plain, key: key, to: url)
        }
    }

    private static func writeEncrypted(_ plain: Data, key: SymmetricKey, to url: URL) -> Bool {
        guard let sealed = try? AES.GCM.seal(plain, using: key),
              let combined = sealed.combined else { return false }
        do {
            try combined.write(to: url, options: .atomic)
            return true
        } catch {
            NSLog("ClipHistory: failed to write history: \(error.localizedDescription)")
            return false
        }
    }

    private static let saveQueue = DispatchQueue(label: "com.weiyuankong.cliphistory.save",
                                                 qos: .utility)

    // MARK: - Load (decrypts + falls back to legacy plaintext)

    private func load() {
        // Without a stored key, leave every history file as it is. Writing a
        // new ciphertext (or deleting the legacy plaintext) would make the
        // next launch unable to read it.
        guard let encryptionKey else { return }

        if let enc = try? Data(contentsOf: saveURL),
           let box = try? AES.GCM.SealedBox(combined: enc),
           let plain = try? AES.GCM.open(box, using: encryptionKey),
           let saved = try? JSONDecoder().decode([ClipItem].self, from: plain) {
            // Same AES-GCM combined blob and ClipItem JSON as previous releases.
            // Retention may drop items that exceed the single cap; it does not
            // change the on-disk schema.
            let kept = HistoryRetention.limiting(
                saved,
                maxCount: maxCount,
                expiryDays: expiryDays,
                isPinned: { $0.pinned },
                date: { $0.date }
            )
            items = kept
            if kept != saved { _ = saveImmediately() }
            return
        }

        // Migrate legacy unencrypted history.json if present
        let legacyURL = saveURL.deletingLastPathComponent().appendingPathComponent("history.json")
        if let data  = try? Data(contentsOf: legacyURL),
           let saved = try? JSONDecoder().decode([ClipItem].self, from: data) {
            items = HistoryRetention.limiting(
                saved,
                maxCount: maxCount,
                expiryDays: expiryDays,
                isPinned: { $0.pinned },
                date: { $0.date }
            )
            // Remove the plaintext file only after the encrypted copy is on disk.
            if saveImmediately() {
                try? FileManager.default.removeItem(at: legacyURL)
            }
        }
    }

    // MARK: - Keychain key management

    private static let keychainService = "com.weiyuankong.cliphistory"
    private static let keychainAccount = "history-encryption-key"

    private static func loadOrCreateKey() -> SymmetricKey? {
        let query: [CFString: Any] = [
            kSecClass:       kSecClassGenericPassword,
            kSecAttrService: keychainService,
            kSecAttrAccount: keychainAccount,
            kSecReturnData:  true,
        ]
        var result: CFTypeRef?
        let copyStatus = SecItemCopyMatching(query as CFDictionary, &result)
        let read = EncryptionKeyPolicy.read(status: copyStatus, data: result as? Data)

        switch EncryptionKeyPolicy.action(for: read) {
        case .useExisting:
            guard let data = result as? Data, data.count == 32 else { return nil }
            return SymmetricKey(data: data)

        case .abort:
            NSLog("ClipHistory: keychain read failed (\(copyStatus)); history file will not be rewritten this launch")
            return nil

        case .createNew(let replaceStale):
            if replaceStale {
                // Wrong-size item only. A failed read never reaches this branch,
                // so a temporarily locked keychain cannot delete a good key.
                SecItemDelete(query as CFDictionary)
            }
            let key     = SymmetricKey(size: .bits256)
            let keyData = key.withUnsafeBytes { Data($0) }
            let add: [CFString: Any] = [
                kSecClass:            kSecClassGenericPassword,
                kSecAttrService:      keychainService,
                kSecAttrAccount:      keychainAccount,
                kSecValueData:        keyData,
                kSecAttrAccessible:   kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ]
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            switch EncryptionKeyPolicy.plan(afterAdd: addStatus) {
            case .useStoredKey:
                return key
            case .rereadExisting:
                var again: CFTypeRef?
                let againStatus = SecItemCopyMatching(query as CFDictionary, &again)
                if againStatus == errSecSuccess, let data = again as? Data, data.count == 32 {
                    return SymmetricKey(data: data)
                }
                NSLog("ClipHistory: keychain already has an entry we cannot use (\(addStatus)); history will not be rewritten")
                return nil
            case .doNotPersistHistory:
                NSLog("ClipHistory: SecItemAdd failed (\(addStatus)); refusing to encrypt history with an unstored key")
                return nil
            }
        }
    }
}

// MARK: - NSImage helpers

private extension NSImage {
    /// Pixel dimensions from the largest representation, falling back to the
    /// point size when no representation reports pixels (e.g. PDF-backed).
    var pixelDimensions: (width: Int, height: Int) {
        let w = representations.map(\.pixelsWide).max() ?? 0
        let h = representations.map(\.pixelsHigh).max() ?? 0
        if w > 0, h > 0 { return (w, h) }
        return (Int(size.width), Int(size.height))
    }

    /// PNG bytes with the longest side capped at `maxSide` (never upscaled).
    func pngData(maxSide: CGFloat) -> Data? {
        let dims = pixelDimensions
        guard dims.width > 0, dims.height > 0, maxSide >= 1 else { return nil }

        let scale = min(maxSide / CGFloat(dims.width), maxSide / CGFloat(dims.height), 1.0)
        let newW  = max(1, Int(floor(CGFloat(dims.width) * scale)))
        let newH  = max(1, Int(floor(CGFloat(dims.height) * scale)))

        let resized = NSImage(size: NSSize(width: newW, height: newH), flipped: false) { [self] rect in
            self.draw(in: rect)
            return true
        }

        guard let tiff   = resized.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .png, properties: [.compressionFactor: 0.85])
    }

    /// A drawing-backed copy capped at `maxSide`; returns self when already
    /// within bounds. Used to keep the decoded-image cache small.
    func downscaledCopy(maxSide: CGFloat) -> NSImage? {
        let dims = pixelDimensions
        guard dims.width > 0, dims.height > 0 else { return nil }
        let longest = max(dims.width, dims.height)
        guard CGFloat(longest) > maxSide else { return self }

        let scale = maxSide / CGFloat(longest)
        let newW  = max(1, Int(CGFloat(dims.width) * scale))
        let newH  = max(1, Int(CGFloat(dims.height) * scale))
        return NSImage(size: NSSize(width: newW, height: newH), flipped: false) { [self] rect in
            self.draw(in: rect)
            return true
        }
    }
}
