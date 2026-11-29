import Foundation
import Testing
@testable import CandleStickLens

@Suite("ScreenerCSV")
struct ScreenerCSVTests {
    /// The owner's export, verbatim: header and the NAM-INDIA row of `29-11-2026-channelascending.csv`.
    private let channelScan = """
        Ticker,Name,Cap,Where,P-Final,Entry bar,Bars ago,Touches,Position,P/B,Lower line,Upper line,Close,Width,Slope / day,Since,Bars,Break on,RSI
        NAM-INDIA.NS,Nippon Life India Asset Management Ltd,Mid,Near lower line,Entry 1,2026-11-19 09:15,17,2,4.5,14.04,1038.5,1206.8,1047,14.99,0.926,2026-10-30 11:15,57,,50.26

        """

    @Test("The owner's channel-scan export gives one NAM-INDIA row and the Channel Ascending pattern")
    func channelScanExport() throws {
        let file = try ScreenerCSV.parse(Data(channelScan.utf8), fileName: "29-11-2026-channelascending.csv")
        #expect(file.patternName == "Channel Ascending")
        #expect(file.skippedRows == 0)
        #expect(file.rows.count == 1)
        let row = try #require(file.rows.first)
        #expect(row.symbol == "NAM-INDIA")
        #expect(row.name == "Nippon Life India Asset Management Ltd")
        #expect(row.close == 1_047)
        #expect(row.lowerLine == 1_038.5 && row.upperLine == 1_206.8)
        #expect(row.details == ["Near lower line", "RSI 50.26"])
        #expect(ScreenerCSV.notes(for: row, fileName: file.fileName)
            == "Screener: 29-11-2026-channelascending.csv · Near lower line · RSI 50.26 · Lower line ₹1,038.50 · Upper line ₹1,206.80")
    }

    @Test("Excel quirks: BOM, CRLF, quoted commas, spaced headers, blank cells and rows, repeated tickers")
    func excelQuirks() throws {
        let text = "\u{FEFF}  TICKER , Stock Name ,close\r\n\"M&M.NS\",\"Mahindra & Mahindra, Ltd\",\"3,140.25\"\r\n"
            + "BAJAJ-AUTO.BO,,\r\n,,\r\nM&M.NS,Repeat,1\r\nNOT A SYMBOL,x,1\r\n"
        let file = try ScreenerCSV.parse(Data(text.utf8), fileName: "zoneEntry_2026-11-29.csv")
        #expect(file.rows.map(\.symbol) == ["M&M", "BAJAJ-AUTO"])
        #expect(file.rows.first?.name == "Mahindra & Mahindra, Ltd")
        #expect(file.rows.first?.close == 3_140.25)
        #expect(file.rows.last?.close == nil && file.rows.last?.name == nil)
        #expect(file.skippedRows == 2, "the repeated M&M and the invalid symbol; blank rows are dropped")
        #expect(file.patternName == "Zone Entry")
    }

    @Test("Semicolon, sep= line, UTF-16 and Windows-1252 files")
    func otherDialects() throws {
        let semicolon = try ScreenerCSV.parse(Data("Symbol;Name;LTP\nIRFC;Indian Railway Finance;143.75\n".utf8),
                                              fileName: "x.csv")
        #expect(semicolon.rows.first?.symbol == "IRFC" && semicolon.rows.first?.close == 143.75)

        let sepLine = try ScreenerCSV.parse(Data("sep=;\r\nTicker;Close\r\nNHPC.NS;83\r\n".utf8), fileName: "x.csv")
        #expect(sepLine.rows.first?.close == 83)

        let utf16 = try #require("Ticker,Close\nNHPC.NS,83\n".data(using: .utf16))
        #expect(try ScreenerCSV.parse(utf16, fileName: "x.csv").rows.first?.symbol == "NHPC")

        let cp1252 = try #require("Ticker,Name\nNHPC.NS,Caf\u{E9} Power\n".data(using: .windowsCP1252))
        #expect(try ScreenerCSV.parse(cp1252, fileName: "x.csv").rows.first?.name == "Café Power")
    }

    @Test("Files without a ticker column or without valid symbols are refused")
    func refusals() {
        #expect(throws: ScreenerCSVError.noTickerColumn) {
            try ScreenerCSV.parse(Data("Name,Close\nX,1\n".utf8), fileName: "x.csv")
        }
        #expect(throws: ScreenerCSVError.noStocks) {
            try ScreenerCSV.parse(Data("Ticker,Close\n,1\nBAD SYMBOL,2\n".utf8), fileName: "x.csv")
        }
    }

    @Test("Pattern names come from the file name", arguments: [
        ("29-11-2026-channelascending.csv", "Channel Ascending"),
        ("zoneEntry_2026-11-29.csv", "Zone Entry"),
        ("hh_hl_entries.csv", "HH HL Entries"),
        ("breakoutretest.CSV", "Breakout Retest"),
        ("Bullish Engulfing scan.csv", "Bullish Engulfing Scan"),
        ("2026-11-29.csv", "Screener Import"),
    ])
    func patternNames(fileName: String, expected: String) {
        #expect(ScreenerCSV.patternName(fromFileName: fileName) == expected)
    }

    @Test("Names file: quoted names, tickers without a suffix, columns in any order")
    func namesFile() throws {
        let text = "Stock Name,Ticker,Close,Sector\n\"Larsen & Toubro, Ltd\",LT,3500,Construction\n"
            + "Nippon Life India Asset Management Ltd,NAM-INDIA.NS,1047,Financial Services\n"
        let info = try #require(StockNamesParser.parse(Data(text.utf8)))
        #expect(info["LT"] == StockInfo(name: "Larsen & Toubro, Ltd", sector: "Construction"))
        #expect(info["NAM-INDIA"]?.sector == "Financial Services")
        #expect(StockNamesParser.parse(Data("Foo,Bar\n1,2\n".utf8)) == nil)
    }
}

@Suite("ScreenerBuyPlan")
struct ScreenerBuyPlanTests {
    @Test("Each stock gets the amount per stock, in list order, capped by the cash left (D18)")
    func plan() {
        let plan = ScreenerBuyPlan(items: [
            .init(id: 0, price: 1_047),  // 9 × ₹1,047 = ₹9,423
            .init(id: 1, price: nil),    // no price → skipped
            .init(id: 2, price: 3_150),  // 3 × ₹3,150 = ₹9,450
            .init(id: 3, price: 143.75), // ₹1,127 left → 7 × ₹143.75 = ₹1,006.25
            .init(id: 4, price: 2_000),  // ₹120.75 left → 0
        ], amountPerStock: 10_000, availableCash: 20_000)
        #expect(plan.lines.map(\.quantity) == [9, 0, 3, 7, 0])
        #expect(Money.isApproximatelyEqual(plan.totalCost, 19_879.25))
        #expect(Money.isApproximatelyEqual(plan.cashAfter, 120.75))
        #expect(plan.buyableCount == 3)
        #expect(plan.line(for: 1)?.price == nil)
    }
}
