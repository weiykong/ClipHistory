import ClipHistoryCore
import Security
import XCTest

final class EncryptionKeyPolicyTests: XCTestCase {
    func testConstantsMatchSecurityFramework() {
        XCTAssertEqual(EncryptionKeyPolicy.errSecSuccess, errSecSuccess)
        XCTAssertEqual(EncryptionKeyPolicy.errSecDuplicateItem, errSecDuplicateItem)
        XCTAssertEqual(EncryptionKeyPolicy.errSecItemNotFound, errSecItemNotFound)
    }

    func testReadMapping() {
        let key = Data(repeating: 7, count: 32)
        XCTAssertEqual(EncryptionKeyPolicy.read(status: errSecSuccess, data: key), .found(byteCount: 32))
        XCTAssertEqual(EncryptionKeyPolicy.read(status: errSecSuccess, data: nil), .found(byteCount: 0))
        XCTAssertEqual(
            EncryptionKeyPolicy.read(status: errSecItemNotFound, data: nil),
            .notFound
        )
        XCTAssertEqual(
            EncryptionKeyPolicy.read(status: errSecInteractionNotAllowed, data: nil),
            .failed(errSecInteractionNotAllowed)
        )
    }

    func testExistingKeyIsUsedWithoutRewrite() {
        XCTAssertEqual(
            EncryptionKeyPolicy.action(for: .found(byteCount: 32)),
            .useExisting
        )
    }

    func testWrongSizeIsReplacedAndFailedReadIsNot() {
        XCTAssertEqual(
            EncryptionKeyPolicy.action(for: .found(byteCount: 16)),
            .createNew(replaceStaleItem: true)
        )
        XCTAssertEqual(
            EncryptionKeyPolicy.action(for: .notFound),
            .createNew(replaceStaleItem: false)
        )
        XCTAssertEqual(
            EncryptionKeyPolicy.action(for: .failed(errSecAuthFailed)),
            .abort
        )
    }

    func testFailedAddDoesNotAuthorizeAHistoryWrite() {
        XCTAssertEqual(EncryptionKeyPolicy.plan(afterAdd: errSecSuccess), .useStoredKey)
        XCTAssertEqual(EncryptionKeyPolicy.plan(afterAdd: errSecDuplicateItem), .rereadExisting)
        XCTAssertEqual(EncryptionKeyPolicy.plan(afterAdd: errSecAllocate), .doNotPersistHistory)
    }
}
