import Foundation

/// Parser for the scanner's `data/daily_bars.csv` (`Ticker,Date,Open,High,Low,Close,Volume`; ~3.8 lakh rows, ~27 MB).
///
/// It runs over the whole file at launch and after every sync, so it works on raw bytes: `memchr` finds line and field
/// breaks, numbers are parsed in place, and a `String` is made only when the ticker changes. Columns are found by
/// header name. Rows that fail to parse are skipped and counted; each symbol's bars come back oldest → newest with
/// one bar per day. Call it from `@concurrent` code — never on the main actor.
nonisolated enum DailyBarsParser {
    nonisolated struct Output: Sendable, Equatable {
        /// Normalized symbol (`NAM-INDIA`) → bars, oldest first.
        var bars: [String: [DailyBar]]
        var skippedRows: Int
    }

    nonisolated enum ParseError: LocalizedError, Equatable {
        case empty
        case missingColumns([String])

        var errorDescription: String? {
            switch self {
            case .empty:
                "The daily price file is empty."
            case let .missingColumns(columns):
                "The daily price file has no \(columns.joined(separator: ", ")) column."
            }
        }
    }

    static func parse(_ data: Data) throws -> Output {
        try data.withUnsafeBytes { raw in
            try parse(raw.bindMemory(to: UInt8.self))
        }
    }

    private static let comma = Int32(UInt8(ascii: ","))
    private static let newline = Int32(UInt8(ascii: "\n"))
    /// 10⁰…10²² — every one exactly representable, so the in-place parse is correctly rounded.
    private static let powersOfTen: [Double] = (1...22).reduce(into: [1.0]) { powers, _ in
        powers.append(powers.last! * 10)
    }

    private static func parse(_ buffer: UnsafeBufferPointer<UInt8>) throws -> Output {
        guard let base = buffer.baseAddress, !buffer.isEmpty else { throw ParseError.empty }
        let end = buffer.count
        var position = 0
        if end >= 3, base[0] == 0xEF, base[1] == 0xBB, base[2] == 0xBF { position = 3 } // UTF-8 BOM

        // Header → column indices.
        let headerStop = lineStop(base, from: position, end: end)
        let header = String(decoding: UnsafeBufferPointer(
            start: base + position, count: trimmedEnd(base, position, headerStop) - position
        ), as: UTF8.self)
        let keys = header.split(separator: ",", omittingEmptySubsequences: false).map { CSVTable.key(String($0)) }
        let required = ["ticker", "date", "open", "high", "low", "close"]
        let missing = required.filter { !keys.contains($0) }
        guard missing.isEmpty,
              let tickerColumn = keys.firstIndex(of: "ticker"), let dateColumn = keys.firstIndex(of: "date"),
              let openColumn = keys.firstIndex(of: "open"), let highColumn = keys.firstIndex(of: "high"),
              let lowColumn = keys.firstIndex(of: "low"), let closeColumn = keys.firstIndex(of: "close")
        else { throw ParseError.missingColumns(missing.map { $0.capitalized }) }
        let volumeColumn = keys.firstIndex(of: "volume")
        let neededFields = ([tickerColumn, dateColumn, openColumn, highColumn, lowColumn, closeColumn]
            + (volumeColumn.map { [$0] } ?? [])).max()! + 1
        position = headerStop + 1

        var starts = [Int](repeating: 0, count: neededFields)
        var stops = [Int](repeating: 0, count: neededFields)
        var output: [String: [DailyBar]] = [:]
        var symbol: String?
        var pending: [DailyBar] = []
        var previousTicker = (start: 0, length: -1)
        var skipped = 0

        func flush() {
            if let symbol, !pending.isEmpty {
                output[symbol, default: []].append(contentsOf: pending)
            }
            pending.removeAll(keepingCapacity: true)
        }

        while position < end {
            let stop = lineStop(base, from: position, end: end)
            let contentEnd = trimmedEnd(base, position, stop)
            defer { position = stop + 1 }
            guard contentEnd > position else { continue } // blank line

            // Split the line into the fields we need.
            var field = 0
            var fieldStart = position
            while field < neededFields {
                let remaining = contentEnd - fieldStart
                let found = remaining > 0 ? memchr(base + fieldStart, comma, remaining) : nil
                let fieldStop = found.map { UnsafeRawPointer(base).distance(to: UnsafeRawPointer($0)) } ?? contentEnd
                starts[field] = fieldStart
                stops[field] = fieldStop
                field += 1
                if found == nil { break }
                fieldStart = fieldStop + 1
            }
            guard field == neededFields else { skipped += 1; continue }

            // Ticker: make a String only when it differs from the previous row's.
            let tickerStart = starts[tickerColumn]
            let tickerLength = stops[tickerColumn] - tickerStart
            if tickerLength != previousTicker.length
                || memcmp(base + tickerStart, base + previousTicker.start, tickerLength) != 0 {
                flush()
                let raw = String(decoding: UnsafeBufferPointer(start: base + tickerStart, count: tickerLength),
                                 as: UTF8.self)
                let normalized = MarketSymbol.normalize(raw)
                symbol = normalized.isEmpty ? nil : normalized
                previousTicker = (tickerStart, tickerLength)
            }

            guard symbol != nil,
                  let day = day(base, starts[dateColumn], stops[dateColumn]),
                  let open = number(base, starts[openColumn], stops[openColumn]),
                  let high = number(base, starts[highColumn], stops[highColumn]),
                  let low = number(base, starts[lowColumn], stops[lowColumn]),
                  let close = number(base, starts[closeColumn], stops[closeColumn]),
                  isPrice(open), isPrice(high), isPrice(low), isPrice(close), low <= high
            else { skipped += 1; continue }
            let volume = volumeColumn.flatMap { number(base, starts[$0], stops[$0]) } ?? 0
            pending.append(DailyBar(
                date: day, open: open, high: high, low: low, close: close,
                volume: volume.isFinite && volume >= 0 ? volume : 0
            ))
        }
        flush()

        // The scanner writes each ticker's bars once, oldest first; repair anything else.
        for key in Array(output.keys) {
            guard let series = output[key] else { continue }
            if !zip(series, series.dropFirst()).allSatisfy({ $0.date < $1.date }) {
                output[key] = oneBarPerDay(series)
            }
        }
        return Output(bars: output, skippedRows: skipped)
    }

    private static func isPrice(_ value: Double) -> Bool { value.isFinite && value > 0 }

    /// Sorts by date and keeps the last bar seen for each day.
    private static func oneBarPerDay(_ bars: [DailyBar]) -> [DailyBar] {
        var byDay: [Int: DailyBar] = [:]
        for bar in bars { byDay[bar.date] = bar }
        return byDay.values.sorted { $0.date < $1.date }
    }

    /// Index of the `\n` ending the line that starts at `start`, or `end`.
    private static func lineStop(_ base: UnsafePointer<UInt8>, from start: Int, end: Int) -> Int {
        guard start < end, let found = memchr(base + start, newline, end - start) else { return end }
        return UnsafeRawPointer(base).distance(to: UnsafeRawPointer(found))
    }

    /// `stop` moved back over a trailing `\r`.
    private static func trimmedEnd(_ base: UnsafePointer<UInt8>, _ start: Int, _ stop: Int) -> Int {
        stop > start && base[stop - 1] == UInt8(ascii: "\r") ? stop - 1 : stop
    }

    /// `yyyy-mm-dd` (optionally followed by a time) → `yyyymmdd`.
    private static func day(_ base: UnsafePointer<UInt8>, _ start: Int, _ stop: Int) -> Int? {
        guard stop - start >= 10, base[start + 4] == UInt8(ascii: "-"), base[start + 7] == UInt8(ascii: "-") else {
            return nil
        }
        var value = 0
        for offset in 0..<10 where offset != 4 && offset != 7 {
            let digit = base[start + offset]
            guard digit >= UInt8(ascii: "0"), digit <= UInt8(ascii: "9") else { return nil }
            value = value * 10 + Int(digit - UInt8(ascii: "0"))
        }
        return MarketCalendar.isValid(value) ? value : nil
    }

    /// `-?digits[.digits]` parsed in place with one correctly rounded division, so the result equals
    /// `Double(String)`. Anything else (exponents, `nan`, very long numbers) goes through `Double(String)`.
    private static func number(_ base: UnsafePointer<UInt8>, _ start: Int, _ stop: Int) -> Double? {
        var index = start
        var stop = stop
        while index < stop, base[index] == UInt8(ascii: " ") { index += 1 }
        while stop > index, base[stop - 1] == UInt8(ascii: " ") { stop -= 1 }
        guard index < stop else { return nil }

        let negative = base[index] == UInt8(ascii: "-")
        if negative { index += 1 }
        var mantissa: UInt64 = 0
        var digits = 0
        var fractionDigits = 0
        var seenPoint = false
        while index < stop {
            let byte = base[index]
            if byte >= UInt8(ascii: "0"), byte <= UInt8(ascii: "9") {
                guard digits < 18 else { return slowNumber(base, start, stop) }
                mantissa = mantissa * 10 + UInt64(byte - UInt8(ascii: "0"))
                digits += 1
                if seenPoint { fractionDigits += 1 }
            } else if byte == UInt8(ascii: "."), !seenPoint {
                seenPoint = true
            } else {
                return slowNumber(base, start, stop)
            }
            index += 1
        }
        guard digits > 0, fractionDigits < powersOfTen.count else { return nil }
        let value = Double(mantissa) / powersOfTen[fractionDigits]
        return negative ? -value : value
    }

    private static func slowNumber(_ base: UnsafePointer<UInt8>, _ start: Int, _ stop: Int) -> Double? {
        let text = String(decoding: UnsafeBufferPointer(start: base + start, count: stop - start), as: UTF8.self)
        return Double(text.trimmingCharacters(in: .whitespaces))
    }
}
