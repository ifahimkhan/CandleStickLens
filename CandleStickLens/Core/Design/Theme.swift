import SwiftUI
import UIKit

/// Design tokens for the broker-app look (D20). Colours are built from RGB components — never parse hex at runtime.
nonisolated enum Theme {
    // MARK: Actions and brand

    /// Links, selected tabs, toggles and the Target line — #387ED1.
    static let accent = Color(red: 56 / 255, green: 126 / 255, blue: 209 / 255)
    /// BUY buttons, the buy order window and BUY badges — #4184F3.
    static let buy = Color(red: 65 / 255, green: 132 / 255, blue: 243 / 255)
    /// SELL / exit buttons, the exit order window and SELL badges — #FF5722.
    static let sell = Color(red: 255 / 255, green: 87 / 255, blue: 34 / 255)

    // MARK: Prices and P&L

    /// Profit, rising prices and the Entry line — #4CAF50.
    static let profit = Color(red: 76 / 255, green: 175 / 255, blue: 80 / 255)
    /// Loss, falling prices and the Stop-loss line — #DF514C.
    static let loss = Color(red: 223 / 255, green: 81 / 255, blue: 76 / 255)
    /// The Target line (D11).
    static let target = accent

    // MARK: Surfaces

    /// Screen background: white in light mode, black in dark mode.
    static let canvas = Color(uiColor: .systemBackground)
    /// Card and sheet fill — the same flat background.
    static let surface = Color(uiColor: .systemBackground)
    /// Search fields, swipe tracks and subtle bands.
    static let fill = Color(uiColor: .secondarySystemBackground)
    /// Hairline dividers and card / field borders.
    static let border = Color(uiColor: .separator)

    /// Buttons, fields, badges and chips.
    static let cornerRadius: CGFloat = 4
    /// Summary cards.
    static let cardRadius: CGFloat = 8
    static let borderWidth: CGFloat = 1
    /// Minimum touch target (Human Interface Guidelines).
    static let minTouch: CGFloat = 44

    /// Spacing scale: 4 / 8 / 12 / 16 / 24.
    nonisolated enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }

    /// Tint for a P&L value or price change: green above zero, red below, secondary at exactly zero.
    static func pnlColor(_ value: Double) -> Color {
        if value > 0 { return profit }
        if value < 0 { return loss }
        return .secondary
    }

    /// A layout-derived length made safe for `.frame` / `.offset`: finite and never negative.
    static func clamped(_ length: CGFloat) -> CGFloat {
        length.isFinite ? max(0, length) : 0
    }
}
