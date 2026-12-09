import ClipHistoryCore
import XCTest

final class ImageDataPolicyTests: XCTestCase {
    /// Minimal PNG byte layout: 8-byte signature + IHDR length/type + w + h.
    /// Only the header matters for the policy decisions under test.
    private func pngHeader(width: UInt32, height: UInt32) -> Data {
        var bytes = [UInt8](repeating: 0, count: 24)
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        for i in 0..<8 { bytes[i] = signature[i] }
        bytes[8] = 0; bytes[9] = 0; bytes[10] = 0; bytes[11] = 13  // chunk length
        bytes[12] = 0x49; bytes[13] = 0x48; bytes[14] = 0x44; bytes[15] = 0x52  // "IHDR"
        func put(_ value: UInt32, at offset: Int) {
            bytes[offset]     = UInt8(truncatingIfNeeded: value >> 24)
            bytes[offset + 1] = UInt8(truncatingIfNeeded: value >> 16)
            bytes[offset + 2] = UInt8(truncatingIfNeeded: value >> 8)
            bytes[offset + 3] = UInt8(truncatingIfNeeded: value)
        }
        put(width, at: 16)
        put(height, at: 20)
        return Data(bytes)
    }

    func testPNGPixelSizeReadsIHDR() {
        let size = ImageDataPolicy.pngPixelSize(pngHeader(width: 1920, height: 1080))
        XCTAssertEqual(size?.width, 1920)
        XCTAssertEqual(size?.height, 1080)
    }

    func testPNGPixelSizeRejectsShortOrForeignData() {
        XCTAssertNil(ImageDataPolicy.pngPixelSize(Data([0x01, 0x02, 0x03])))
        XCTAssertNil(ImageDataPolicy.pngPixelSize(Data()))
    }

    func testPNGPixelSizeRejectsCorruptSignatureAndType() {
        var badSignature = pngHeader(width: 10, height: 10)
        badSignature[0] = 0x00
        XCTAssertNil(ImageDataPolicy.pngPixelSize(badSignature))

        var badType = pngHeader(width: 10, height: 10)
        badType[12] = 0x78  // not "IHDR"
        XCTAssertNil(ImageDataPolicy.pngPixelSize(badType))
    }

    func testPNGPixelSizeRejectsZeroDimensions() {
        XCTAssertNil(ImageDataPolicy.pngPixelSize(pngHeader(width: 0, height: 10)))
        XCTAssertNil(ImageDataPolicy.pngPixelSize(pngHeader(width: 10, height: 0)))
    }

    func testCanStoreAsIsAcceptsTypicalScreenshot() {
        // A Retina screenshot is well inside both caps.
        XCTAssertTrue(ImageDataPolicy.canStoreAsIs(pngHeader(width: 3456, height: 2234)))
    }

    func testCanStoreAsIsRejectsOversizedPixels() {
        XCTAssertFalse(ImageDataPolicy.canStoreAsIs(pngHeader(width: 8000, height: 100)))
        XCTAssertFalse(ImageDataPolicy.canStoreAsIs(pngHeader(width: 4097, height: 4097)))
    }

    func testCanStoreAsIsAcceptsPixelCapBoundary() {
        XCTAssertTrue(ImageDataPolicy.canStoreAsIs(pngHeader(width: 4096, height: 2048)))
    }

    func testCanStoreAsIsRejectsOversizedBytes() {
        var big = pngHeader(width: 100, height: 100)
        big.append(Data(repeating: 0, count: ImageDataPolicy.maxStoredBytes + 1))
        XCTAssertFalse(ImageDataPolicy.canStoreAsIs(big))

        var atCap = pngHeader(width: 100, height: 100)
        atCap.append(Data(repeating: 0, count: ImageDataPolicy.maxStoredBytes - atCap.count))
        XCTAssertEqual(atCap.count, ImageDataPolicy.maxStoredBytes)
        XCTAssertTrue(ImageDataPolicy.canStoreAsIs(atCap))
    }

    func testDownscaleFactorLeavesSmallImagesAlone() {
        XCTAssertEqual(ImageDataPolicy.downscaleFactor(width: 1920, height: 1080), 1)
        XCTAssertEqual(ImageDataPolicy.downscaleFactor(width: 4096, height: 4096), 1)
    }

    func testDownscaleFactorCapsTheLongestSide() {
        XCTAssertEqual(ImageDataPolicy.downscaleFactor(width: 8192, height: 4096), 0.5,
                       accuracy: 0.0001)
        // The factor is driven by the longest side only.
        XCTAssertEqual(ImageDataPolicy.downscaleFactor(width: 2048, height: 9000),
                       ImageDataPolicy.downscaleFactor(width: 9000, height: 2048),
                       accuracy: 0.0001)
    }
}