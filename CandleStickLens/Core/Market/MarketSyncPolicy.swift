import Foundation

/// When the app syncs by itself (D16): at most once a day, after the scanner has published that day's bars.
///
/// The `stock-entry` workflow commits completed daily bars from 16:13 IST on weekdays (backups 17:17 and 19:53) and
/// never commits a half-day candle. So a check is worth making once the clock passes 17:30 IST; until then the
/// previous check already saw the newest data. **Sync now** covers late runs.
nonisolated enum MarketSyncPolicy {
    static let publishHour = 17
    static let publishMinute = 30

    /// The most recent 17:30 IST at or before `now`.
    static func latestPublishTime(atOrBefore now: Date) -> Date {
        let calendar = MarketCalendar.calendar
        let today = calendar.date(bySettingHour: publishHour, minute: publishMinute, second: 0, of: now) ?? now
        if today <= now { return today }
        return calendar.date(byAdding: .day, value: -1, to: today) ?? today
    }

    /// `true` when there has never been a successful check, or the last one happened before the latest publish time.
    static func isAutoSyncDue(lastCheckedAt: Date?, now: Date) -> Bool {
        guard let lastCheckedAt else { return true }
        return lastCheckedAt < latestPublishTime(atOrBefore: now)
    }
}
