import Foundation
import Testing
@testable import CandleStickLens

/// Asserts the exact strings documented in CLAUDE.md on iOS. Failure messages include Unicode scalars, because a
/// U+2212 minus or a non-breaking space looks identical to the expected text in a log.
@Suite("INRFormat")
struct INRFormatTests {
    private static func scalars(_ text: String) -> String {
        text.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ")
    }

    @Test("Currency uses ₹ and Indian grouping", arguments: [
        (125_000.0, "₹1,25,000.00"), (12_345_678.9, "₹1,23,45,678.90"),
    ])
    func currency(value: Double, expected: String) {
        let actual = INRFormat.currency(value)
        #expect(actual == expected, "got \(actual) [\(Self.scalars(actual))]")
    }

    @Test("Signed currency shows + and an ASCII hyphen, and leaves zero unsigned", arguments: [
        (1_250.5, "+₹1,250.50"), (-500.0, "-₹500.00"), (0.0, "₹0.00"),
    ])
    func signedCurrency(value: Double, expected: String) {
        let actual = INRFormat.signedCurrency(value)
        #expect(actual == expected, "got \(actual) [\(Self.scalars(actual))]")
    }

    @Test("Signed percent takes percent units", arguments: [
        (4.5845272206303695, "+4.58%"), (-1.5, "-1.50%"), (0.0, "0.00%"),
    ])
    func signedPercent(value: Double, expected: String) {
        let actual = INRFormat.signedPercent(value)
        #expect(actual == expected, "got \(actual) [\(Self.scalars(actual))]")
    }

    @Test("Quantities use Indian grouping")
    func quantity() {
        let actual = INRFormat.quantity(125_000)
        #expect(actual == "1,25,000", "got \(actual) [\(Self.scalars(actual))]")
    }
}
