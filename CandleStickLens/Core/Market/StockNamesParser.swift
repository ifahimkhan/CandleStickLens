import Foundation

/// Reads company names and sectors from the scanner's universe file
/// (`Final_data_greater_1000_debt_0.02.csv`: `Stock Name,Ticker,Close,…,Sector`), which names every ticker in
/// `daily_bars.csv`. Columns are found by name, so their order may change.
nonisolated enum StockNamesParser {
    /// Normalized symbol → name and sector; `nil` when the file has no ticker or name column.
    static func parse(_ data: Data) -> [String: StockInfo]? {
        guard let table = CSVTable.parse(data),
              let tickerColumn = table.column(["ticker", "symbol"]),
              let nameColumn = table.column(["stockname", "name", "companyname"])
        else { return nil }
        let sectorColumn = table.column(["sector"])

        var info: [String: StockInfo] = [:]
        for row in table.rows {
            guard let ticker = CSVTable.cell(row, tickerColumn), let name = CSVTable.cell(row, nameColumn) else {
                continue
            }
            let symbol = MarketSymbol.normalize(ticker)
            guard !symbol.isEmpty, info[symbol] == nil else { continue }
            info[symbol] = StockInfo(name: name, sector: CSVTable.cell(row, sectorColumn))
        }
        return info
    }
}
