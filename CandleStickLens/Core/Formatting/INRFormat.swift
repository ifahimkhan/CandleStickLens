import Foundation

/// The only formatter for money, percentages and quantities shown in the app (decision D15).
///
/// Always Indian grouping (`en_IN`), the ₹ symbol and 2 decimals, independent of the device locale.
nonisolated enum INRFormat {
    static let locale = Locale(identifier: "en_IN")

    private static var currencyStyle: FloatingPointFormatStyle<Double>.Currency {
        FloatingPointFormatStyle<Double>.Currency(code: "INR", locale: locale)
            .precision(.fractionLength(2))
    }

    /// `₹1,25,000.00`, `₹1,23,45,678.90`.
    static func currency(_ value: Double) -> String {
        value.formatted(currencyStyle)
    }

    /// `+₹1,250.50`, `-₹500.00`; zero renders unsigned as `₹0.00`.
    static func signedCurrency(_ value: Double) -> String {
        value.formatted(currencyStyle.sign(strategy: .always(showZero: false)))
    }

    /// Takes percent units: `4.5845` → `+4.58%`, `-1.5` → `-1.50%`, `0` → `0.00%`.
    ///
    /// Percent styles spell the zero option `includingZero:`; currency styles spell it `showZero:`.
    static func signedPercent(_ percent: Double) -> String {
        (percent / 100).formatted(
            .percent
                .precision(.fractionLength(2))
                .locale(locale)
                .sign(strategy: .always(includingZero: false))
        )
    }

    /// `1,25,000`.
    static func quantity(_ value: Int) -> String {
        value.formatted(.number.locale(locale))
    }
}
