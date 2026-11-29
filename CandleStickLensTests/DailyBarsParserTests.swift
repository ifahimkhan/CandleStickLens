import Foundation
import Testing
@testable import CandleStickLens

/// Inline CSV only — the real 27 MB file is never downloaded in unit tests.
@Suite("DailyBarsParser")
struct DailyBarsParserTests {
    private func parse(_ text: String) throws -> DailyBarsParser.Output {
        try DailyBarsParser.parse(Data(text.utf8))
    }

    @Test("The scanner's format parses into bars per normalized symbol, oldest first")
    func scannerFormat() throws {
        let output = try parse("""
            Ticker,Date,Open,High,Low,Close,Volume
            NAM-INDIA.NS,2026-11-25,1040.6500,1045.8500,1017.7000,1030.0000,512340.0000
            NAM-INDIA.NS,2026-11-26,1031.9000,1060.3000,1025.0000,1050.0000,601234.0000
            NAM-INDIA.NS,2026-11-27,1051.7500,1061.0000,1036.0000,1047.0000,704703.0000
            M&M.NS,2026-11-27,3120.5000,3150.0000,3100.0000,3140.2500,1000.0000

            """)
        #expect(output.skippedRows == 0)
        #expect(Set(output.bars.keys) == ["NAM-INDIA", "M&M"])
        let bars = try #require(output.bars["NAM-INDIA"])
        #expect(bars.map(\.date) == [20_261_125, 20_261_126, 20_261_127])
        #expect(bars.last == DailyBar(
            date: 20_261_127, open: 1_051.75, high: 1_061, low: 1_036, close: 1_047, volume: 704_703
        ))
    }

    @Test("A BOM, CRLF, reordered columns and a missing Volume column are tolerated")
    func tolerantHeader() throws {
        let output = try parse("\u{FEFF}Date,ticker,Close,Low,High,Open\r\n2026-11-27,SUZLON.NS,53.00,52.10,53.40,52.35\r\n")
        #expect(output.bars["SUZLON"] == [
            DailyBar(date: 20_261_127, open: 52.35, high: 53.40, low: 52.10, close: 53, volume: 0),
        ])
    }

    @Test("Malformed rows are skipped and counted; order and repeated days are repaired")
    func malformedRows() throws {
        let output = try parse("""
            Ticker,Date,Open,High,Low,Close,Volume
            IRFC.NS,2026-11-26,140,142,139,141,1
            IRFC.NS,2026-11-25,138,140,137,139,1
            IRFC.NS,2026-11-26,140,143,139,142.5,1
            IRFC.NS,2026-13-01,1,1,1,1,1
            IRFC.NS,2026-11-27,nan,1,1,1,1
            IRFC.NS,2026-11-27,10,9,11,10,1
            IRFC.NS,2026-11-27,0,1,1,1,1
            IRFC.NS,2026-11-27
            ,2026-11-27,1,1,1,1,1
            """)
        #expect(output.skippedRows == 6)
        #expect(output.bars["IRFC"]?.map(\.date) == [20_261_125, 20_261_126])
        #expect(output.bars["IRFC"]?.last?.close == 142.5, "the later row for a repeated day wins")
    }

    @Test("In-place number parsing equals Double(String) exactly", arguments: [
        "52.3500", "1047.0000", "0.05", "3121.15", "100000.95", "1.5e+07", "2869650.0000",
    ])
    func exactNumbers(text: String) throws {
        let output = try parse("Ticker,Date,Open,High,Low,Close,Volume\nX.NS,2026-11-27,\(text),\(text),\(text),\(text),\(text)\n")
        let bar = try #require(output.bars["X"]?.first)
        #expect(bar.close == Double(text))
        #expect(bar.volume == Double(text))
    }

    @Test("A file without price columns, or an empty one, is refused with a readable error")
    func refusals() {
        #expect(throws: DailyBarsParser.ParseError.missingColumns(["Close"])) {
            try parse("Ticker,Date,Open,High,Low\nX.NS,2026-11-27,1,1,1\n")
        }
        #expect(throws: DailyBarsParser.ParseError.empty) { try DailyBarsParser.parse(Data()) }
    }
}

@Suite("BarsSnapshot")
struct BarsSnapshotTests {
    @Test("Bars round-trip through the binary snapshot; an incompatible snapshot reads as no cache")
    func roundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        let bars = PreviewMarketData.dataset.bars
        try BarsSnapshot.write(bars, to: url)
        #expect(BarsSnapshot.read(from: url) == bars)

        var future = BarsSnapshot(bars)
        future.version += 1
        #expect(future.decoded() == nil)
        var damaged = BarsSnapshot(["X": [DailyBar(date: 20_261_127, open: 1, high: 1, low: 1, close: 1, volume: 1)]])
        damaged.bars["X"]?.removeLast()
        #expect(damaged.decoded() == nil)
        #expect(BarsSnapshot.read(from: url.appending(path: "missing")) == nil)
    }
}

@Suite("Market symbols, calendar and dataset")
struct MarketDatasetTests {
    @Test("Exchange tickers normalize to NSE symbols", arguments: [
        ("NAM-INDIA.NS", "NAM-INDIA"), (" nse:suzlon ", "SUZLON"), ("500325.BO", "500325"),
        ("M&M.NS", "M&M"), ("BAJAJ-AUTO", "BAJAJ-AUTO"), ("irfc.ns", "IRFC"),
    ])
    func normalize(raw: String, expected: String) {
        #expect(MarketSymbol.normalize(raw) == expected)
    }

    @Test("A bar day maps to its 15:30 IST close and back, and formats as a short date")
    func calendar() throws {
        let close = try #require(MarketCalendar.closeTime(of: 20_261_127))
        #expect(close.timeIntervalSince1970 == 1_795_773_600) // 2026-11-27 10:00 UTC
        #expect(MarketCalendar.day(of: close) == 20_261_127)
        #expect(MarketCalendar.text(20_261_127) == "27 Nov")
        #expect(MarketCalendar.text(20_261_127, withYear: true) == "27 Nov 2026")
        #expect(MarketCalendar.closeTime(of: 20_261_332) == nil)
    }

    @Test("Quotes carry the latest close and the change from the previous close")
    func quotes() throws {
        func bar(_ day: Int, _ close: Double) -> DailyBar {
            DailyBar(date: day, open: close, high: close, low: close, close: close, volume: 1)
        }
        let dataset = MarketDataset(
            bars: ["NAM-INDIA": [bar(20_261_126, 1_050), bar(20_261_127, 1_047)], "NEWLISTING": [bar(20_261_127, 10)]],
            info: ["NAM-INDIA": StockInfo(name: "Nippon Life India Asset Management Ltd", sector: "Financial Services")]
        )
        #expect(dataset.quotes.map(\.symbol) == ["NAM-INDIA", "NEWLISTING"])
        #expect(dataset.latestDate == 20_261_127)
        let quote = try #require(dataset.quote(for: "nam-india.ns"))
        #expect(quote.close == 1_047 && quote.previousClose == 1_050)
        #expect(quote.change == -3)
        #expect(abs((quote.changePercent ?? 0) + 0.285_714_285_7) < 1e-9)
        #expect(quote.name == "Nippon Life India Asset Management Ltd")
        #expect(dataset.quote(for: "NEWLISTING")?.changePercent == nil, "one bar has no previous close")
        #expect(dataset.recentBars(for: "NAM-INDIA", limit: 1).map(\.close) == [1_047])
    }

    @Test("Preview market data: 120 weekday bars per symbol ending 27 Nov at the sample LTPs")
    func previewData() throws {
        let dataset = PreviewMarketData.dataset
        #expect(dataset.latestDate == 20_261_127)
        #expect(dataset.bars.count == PreviewMarketData.stocks.count)
        #expect(dataset.quote(for: "SUZLON")?.close == 53)
        #expect(dataset.quote(for: "BHARATBIJ")?.close == 3_150)
        #expect(dataset.quote(for: "NAM-INDIA")?.close == 1_047)
        for (symbol, series) in dataset.bars {
            #expect(series.count == 120, "\(symbol)")
            #expect(series.allSatisfy { $0.low <= min($0.open, $0.close) && $0.high >= max($0.open, $0.close) }, "\(symbol)")
            #expect(zip(series, series.dropFirst()).allSatisfy { $0.date < $1.date }, "\(symbol)")
        }
    }
}
