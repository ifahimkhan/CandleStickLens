import Foundation

/// Maps exchange tickers from the market data and screener files to the plain NSE symbols trades use.
nonisolated enum MarketSymbol {
    /// `"NAM-INDIA.NS"` → `"NAM-INDIA"`, `" nse:suzlon "` → `"SUZLON"`, `"500325.BO"` → `"500325"`.
    /// Trims, uppercases, and drops an `NSE:` / `BSE:` prefix and a `.NS` / `.BO` suffix.
    static func normalize(_ raw: String) -> String {
        var symbol = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        for prefix in ["NSE:", "BSE:"] where symbol.hasPrefix(prefix) {
            symbol.removeFirst(prefix.count)
        }
        for suffix in [".NS", ".BO"] where symbol.hasSuffix(suffix) {
            symbol.removeLast(suffix.count)
        }
        return symbol.trimmingCharacters(in: .whitespaces)
    }
}
