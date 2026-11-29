import Foundation

/// Parsing and formatting for text-backed number fields.
///
/// Fields keep the typed text and parse it on every keystroke. `TextField(value:format:)` only commits on Return
/// or focus loss, and the decimal pad has no Return key — so a button could act on a stale value.
nonisolated enum DecimalInput {
    /// `"1,25,000.50"` → 125000.5. `nil` for empty, malformed, non-finite or negative input.
    static func parse(_ text: String) -> Double? {
        let cleaned = text.filter { !$0.isWhitespace && $0 != "," && $0 != "₹" }
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite, value >= 0 else { return nil }
        return value
    }

    /// Whole-number input such as a share quantity: `"1,200"` → 1200.
    static func parseInt(_ text: String) -> Int? {
        let cleaned = text.filter { !$0.isWhitespace && $0 != "," }
        guard !cleaned.isEmpty, let value = Int(cleaned), value >= 0 else { return nil }
        return value
    }

    /// Plain, editable text for a price: `52.35`, `3120` — no grouping, at most 2 decimals.
    static func text(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(INRFormat.locale))
    }
}
