import Foundation

/// NSE trading-day helpers, always in IST regardless of the device time zone.
nonisolated enum MarketCalendar {
    static let timeZone = TimeZone(identifier: "Asia/Kolkata") ?? TimeZone(secondsFromGMT: 19_800) ?? .current

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }()

    private static let monthAbbreviations = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ]

    /// 15:30 IST on `day` (`yyyymmdd`) — the NSE close, which is when a daily close is recorded.
    static func closeTime(of day: Int) -> Date? {
        guard isValid(day) else { return nil }
        return calendar.date(from: DateComponents(
            year: day / 10_000, month: day / 100 % 100, day: day % 100, hour: 15, minute: 30
        ))
    }

    /// The IST calendar day of `date` as `yyyymmdd`.
    static func day(of date: Date) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }

    static func isValid(_ day: Int) -> Bool {
        (1...12).contains(day / 100 % 100) && (1...31).contains(day % 100) && day / 10_000 >= 1_900
    }

    /// `20261127` → `"27 Nov"`; with `withYear`, `"27 Nov 2026"`.
    static func text(_ day: Int, withYear: Bool = false) -> String {
        guard isValid(day) else { return "—" }
        let label = "\(day % 100) \(monthAbbreviations[day / 100 % 100 - 1])"
        return withYear ? "\(label) \(day / 10_000)" : label
    }
}
