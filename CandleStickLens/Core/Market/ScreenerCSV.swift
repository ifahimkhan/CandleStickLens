import Foundation

/// One stock from a screener export.
nonisolated struct ScreenerRow: Sendable, Equatable, Identifiable {
    /// Position in the file, from 0 — stable within one import.
    var id: Int
    /// Normalized NSE symbol (`NAM-INDIA`).
    var symbol: String
    var name: String?
    /// The screener's close — used only when the synced market data has no price for the symbol.
    var close: Double?
    var lowerLine: Double?
    var upperLine: Double?
    /// Short facts for the pick list and the trade notes, e.g. `["Near lower line", "RSI 50.26"]`.
    var details: [String]
}

/// A parsed screener CSV, ready for the import pick list (D19).
nonisolated struct ScreenerFile: Sendable, Equatable {
    var fileName: String
    /// Suggested pattern for the trades, from the file name: `29-11-2026-channelascending.csv` → `Channel Ascending`.
    var patternName: String
    var rows: [ScreenerRow]
    /// Rows without a usable ticker, and repeats of a ticker already listed.
    var skippedRows: Int
}

nonisolated enum ScreenerCSVError: LocalizedError, Equatable {
    case unreadableText
    case noTickerColumn
    case noStocks

    var errorDescription: String? {
        switch self {
        case .unreadableText:
            "This file isn't a text CSV. In Excel, use File → Save As → CSV UTF-8."
        case .noTickerColumn:
            "No Ticker or Symbol column was found in the header row."
        case .noStocks:
            "The file has a Ticker column but no valid NSE symbols."
        }
    }
}

/// Reads screener exports such as the owner's channel scans (`Ticker,Name,…,Lower line,Upper line,Close,…`).
/// Only a ticker column is required; `Close`, `Lower line` and `Upper line` are optional.
nonisolated enum ScreenerCSV {
    static func parse(_ data: Data, fileName: String) throws -> ScreenerFile {
        guard let table = CSVTable.parse(data) else { throw ScreenerCSVError.unreadableText }
        guard let tickerColumn = table.column(["ticker", "symbol", "tradingsymbol", "nsecode", "nsesymbol"]) else {
            throw ScreenerCSVError.noTickerColumn
        }
        let nameColumn = table.column(["name", "stockname", "companyname"])
        let closeColumn = table.column(["close", "ltp", "lastprice", "cmp", "price"])
        let lowerColumn = table.column(["lowerline"])
        let upperColumn = table.column(["upperline"])
        let whereColumn = table.column(["where"])
        let rsiColumn = table.column(["rsi"])

        var rows: [ScreenerRow] = []
        var seen = Set<String>()
        var skipped = 0
        for row in table.rows {
            let symbol = CSVTable.cell(row, tickerColumn).map(MarketSymbol.normalize) ?? ""
            guard TradeDraft.isValidSymbol(symbol), seen.insert(symbol).inserted else {
                skipped += 1
                continue
            }
            var details: [String] = []
            if let place = CSVTable.cell(row, whereColumn) { details.append(place) }
            if let rsi = CSVTable.number(row, rsiColumn) {
                details.append("RSI \(rsi.formatted(.number.precision(.fractionLength(0...2)).locale(INRFormat.locale)))")
            }
            rows.append(ScreenerRow(
                id: rows.count,
                symbol: symbol,
                name: CSVTable.cell(row, nameColumn),
                close: CSVTable.number(row, closeColumn).flatMap { $0 > 0 ? $0 : nil },
                lowerLine: CSVTable.number(row, lowerColumn),
                upperLine: CSVTable.number(row, upperColumn),
                details: details
            ))
        }
        guard !rows.isEmpty else { throw ScreenerCSVError.noStocks }
        return ScreenerFile(
            fileName: fileName,
            patternName: patternName(fromFileName: fileName),
            rows: rows,
            skippedRows: skipped
        )
    }

    /// Notes stored on a trade bought from `row`: file, screener facts and channel lines — never a stop-loss or
    /// target (D17).
    static func notes(for row: ScreenerRow, fileName: String) -> String {
        var parts = ["Screener: \(fileName)"] + row.details
        if let lower = row.lowerLine { parts.append("Lower line \(INRFormat.currency(lower))") }
        if let upper = row.upperLine { parts.append("Upper line \(INRFormat.currency(upper))") }
        return parts.joined(separator: " · ")
    }

    // MARK: Pattern name

    /// `29-11-2026-channelascending.csv` → `Channel Ascending`; `zoneEntry_2026-11-29.csv` → `Zone Entry`.
    /// Dates and digits are dropped, camelCase and `-`/`_` split words, and run-together lowercase words are split
    /// with a small chart-pattern vocabulary. Empty → `Screener Import`.
    static func patternName(fromFileName fileName: String) -> String {
        let base = (fileName as NSString).deletingPathExtension
        let tokens = base.split { !$0.isLetter }.map(String.init)
        let words = tokens.flatMap(splitCamelCase).flatMap(segment)
        guard !words.isEmpty else { return "Screener Import" }
        return words.map { word in
            acronyms.contains(word.lowercased()) ? word.uppercased() : word.prefix(1).uppercased() + word.dropFirst().lowercased()
        }.joined(separator: " ")
    }

    private static let acronyms: Set<String> = ["rsi", "ema", "sma", "macd", "vcp", "hh", "hl", "lh", "ll", "nse", "bse"]

    private static let vocabulary: Set<String> = [
        "all", "ascending", "average", "bar", "base", "bearish", "bottom", "bounce", "box", "breakdown", "breakout",
        "bullish", "channel", "consolidation", "cross", "crossover", "cup", "daily", "darvas", "descending", "double",
        "down", "ema", "engulfing", "entry", "evening", "falling", "flag", "gap", "golden", "handle", "hammer", "head",
        "high", "higher", "highs", "hh", "hl", "inside", "inverse", "level", "line", "lines", "low", "lower", "lows",
        "macd", "momentum", "monthly", "morning", "moving", "near", "new", "pennant", "pullback", "range", "retest",
        "reversal", "rising", "rounding", "rsi", "scan", "screener", "shoulders", "sma", "squeeze", "star", "stocks",
        "support", "resistance", "swing", "tight", "top", "trend", "triangle", "triple", "up", "vcp", "volume",
        "wedge", "weekly", "zone",
    ]

    /// `channelAscending` → `["channel", "Ascending"]`.
    private static func splitCamelCase(_ token: String) -> [String] {
        var words: [String] = []
        var current = ""
        for character in token {
            if character.isUppercase, let last = current.last, last.isLowercase {
                words.append(current)
                current = ""
            }
            current.append(character)
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    /// Splits a run-together word into the fewest vocabulary words (`channelascending` → `channel ascending`);
    /// returns the word unchanged when it can't be split completely.
    private static func segment(_ word: String) -> [String] {
        let lower = Array(word.lowercased())
        guard lower.count > 3, !vocabulary.contains(String(lower)) else { return [word] }
        // best[i] = fewest words covering lower[0..<i], with the start of the last word.
        var best: [(count: Int, start: Int)?] = Array(repeating: nil, count: lower.count + 1)
        best[0] = (0, 0)
        for end in 1...lower.count {
            for start in 0..<end {
                guard let previous = best[start], vocabulary.contains(String(lower[start..<end])) else { continue }
                if best[end] == nil || previous.count + 1 < best[end]!.count {
                    best[end] = (previous.count + 1, start)
                }
            }
        }
        guard best[lower.count] != nil else { return [word] }
        var pieces: [String] = []
        var end = lower.count
        while end > 0, let step = best[end] {
            pieces.insert(String(lower[step.start..<end]), at: 0)
            end = step.start
        }
        return pieces
    }
}
