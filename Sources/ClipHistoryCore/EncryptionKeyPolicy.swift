import Foundation

/// Decides whether a history file may be written, given Keychain results.
///
/// A failed `SecItemAdd` must not be followed by encrypting history with a key
/// that was never stored: the next launch would generate a different key and
/// the file would be unreadable. A failed read (locked keychain, auth error)
/// must also not delete the existing item.
public enum EncryptionKeyPolicy {
    /// Security.framework `errSecSuccess`.
    public static let errSecSuccess: Int32 = 0
    /// Security.framework `errSecDuplicateItem`.
    public static let errSecDuplicateItem: Int32 = -25299
    /// Security.framework `errSecItemNotFound`.
    public static let errSecItemNotFound: Int32 = -25300

    public enum Read: Equatable {
        case found(byteCount: Int)
        case notFound
        case failed(Int32)
    }

    public enum Action: Equatable {
        case useExisting
        /// Insert a new key. Delete the current item first only when it exists
        /// and is the wrong size — never when the read itself failed.
        case createNew(replaceStaleItem: Bool)
        case abort
    }

    public enum AddPlan: Equatable {
        case useStoredKey
        /// Add reported a duplicate. Read the item again and use it only if it
        /// is a 32-byte key. Do not keep the key that failed to store.
        case rereadExisting
        case doNotPersistHistory
    }

    public static func read(status: Int32, data: Data?) -> Read {
        if status == errSecSuccess {
            return .found(byteCount: data?.count ?? 0)
        }
        if status == errSecItemNotFound {
            return .notFound
        }
        return .failed(status)
    }

    public static func action(for read: Read) -> Action {
        switch read {
        case .found(let count) where count == 32:
            return .useExisting
        case .found:
            return .createNew(replaceStaleItem: true)
        case .notFound:
            return .createNew(replaceStaleItem: false)
        case .failed:
            return .abort
        }
    }

    public static func plan(afterAdd status: Int32) -> AddPlan {
        if status == errSecSuccess { return .useStoredKey }
        if status == errSecDuplicateItem { return .rereadExisting }
        return .doNotPersistHistory
    }
}
