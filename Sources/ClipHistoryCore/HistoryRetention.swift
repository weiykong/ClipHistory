import Foundation

/// History cap and optional time expiry.
///
/// Input is newest-first. Pinned entries are kept ahead of unpinned ones and
/// are not expired. The result never contains more than `maxCount` entries:
/// pins fill the budget first, then the newest unpinned entries take whatever
/// room is left. `expiryDays == 0` disables expiry.
public enum HistoryRetention {
    public static func limiting<T>(
        _ items: [T],
        maxCount: Int,
        expiryDays: Int,
        now: Date = Date(),
        isPinned: (T) -> Bool,
        date: (T) -> Date
    ) -> [T] {
        let limit = max(0, maxCount)
        let days = max(0, expiryDays)
        let cutoff: Date? = days > 0
            ? now.addingTimeInterval(-TimeInterval(days) * 24 * 60 * 60)
            : nil

        var pinned: [T] = []
        var unpinned: [T] = []
        pinned.reserveCapacity(min(items.count, limit))
        for item in items {
            if isPinned(item) {
                pinned.append(item)
            } else if let cutoff, date(item) < cutoff {
                continue
            } else {
                unpinned.append(item)
            }
        }

        let keptPinned = Array(pinned.prefix(limit))
        let room = limit - keptPinned.count
        return keptPinned + Array(unpinned.prefix(room))
    }
}
