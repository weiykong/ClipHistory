import ClipHistoryCore
import XCTest

final class HistoryRetentionTests: XCTestCase {
    private struct Entry: Equatable {
        var id: String
        var pinned: Bool
        var date: Date
    }

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func limit(
        _ items: [Entry],
        max: Int,
        expiry: Int = 0,
        now: Date? = nil
    ) -> [Entry] {
        HistoryRetention.limiting(
            items,
            maxCount: max,
            expiryDays: expiry,
            now: now ?? self.now,
            isPinned: { $0.pinned },
            date: { $0.date }
        )
    }

    private func entry(_ id: String, pinned: Bool = false, age: TimeInterval = 0) -> Entry {
        Entry(id: id, pinned: pinned, date: now.addingTimeInterval(-age))
    }

    func testUnpinnedListIsCappedToMaxItems() {
        let items = (0..<10).map { entry("u\($0)", age: TimeInterval($0)) }
        let kept = limit(items, max: 4)
        XCTAssertEqual(kept.map(\.id), ["u0", "u1", "u2", "u3"])
    }

    func testPinnedAndUnpinnedShareOneCap() {
        let items = [
            entry("u0"),
            entry("p0", pinned: true, age: 10),
            entry("u1", age: 20),
            entry("p1", pinned: true, age: 30),
            entry("u2", age: 40),
            entry("u3", age: 50),
        ]
        let kept = limit(items, max: 3)
        XCTAssertEqual(kept.map(\.id), ["p0", "p1", "u0"])
        XCTAssertEqual(kept.count, 3)
    }

    func testPinsBeyondTheCapDropTheOldestPins() {
        let items = [
            entry("p0", pinned: true),
            entry("u0", age: 5),
            entry("p1", pinned: true, age: 10),
            entry("p2", pinned: true, age: 20),
            entry("p3", pinned: true, age: 30),
            entry("p4", pinned: true, age: 40),
        ]
        let kept = limit(items, max: 3)
        XCTAssertEqual(kept.map(\.id), ["p0", "p1", "p2"])
    }

    func testExpiryDropsOldUnpinnedAndKeepsOldPins() {
        let day: TimeInterval = 24 * 60 * 60
        let items = [
            entry("fresh", age: day),
            entry("old-pin", pinned: true, age: 30 * day),
            entry("old", age: 10 * day),
        ]
        let kept = limit(items, max: 50, expiry: 7)
        XCTAssertEqual(kept.map(\.id), ["old-pin", "fresh"])
    }

    func testExpiryOffKeepsOldUnpinnedClips() {
        let day: TimeInterval = 24 * 60 * 60
        let items = [entry("old", age: 400 * day), entry("pin", pinned: true, age: 400 * day)]
        XCTAssertEqual(limit(items, max: 50, expiry: 0).map(\.id), ["pin", "old"])
        XCTAssertEqual(limit(items, max: 50, expiry: -3).map(\.id), ["pin", "old"])
    }

    func testExpiryBoundaryIsStrictlyOlderThanTheWindow() {
        let day: TimeInterval = 24 * 60 * 60
        let cutoff = now.addingTimeInterval(-day)
        let exactly = Entry(id: "exact", pinned: false, date: cutoff)
        let older = Entry(id: "older", pinned: false, date: cutoff.addingTimeInterval(-1))
        let kept = limit([exactly, older], max: 10, expiry: 1)
        XCTAssertEqual(kept.map(\.id), ["exact"])
    }

    func testZeroOrNegativeMaxKeepsNothing() {
        let items = [entry("a"), entry("b", pinned: true)]
        XCTAssertTrue(limit(items, max: 0).isEmpty)
        XCTAssertTrue(limit(items, max: -1).isEmpty)
    }
}
