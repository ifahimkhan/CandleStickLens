import SwiftUI
import UIKit

/// Flat 2.0 design tokens. Colours are built from RGB components — never parse hex at runtime.
nonisolated enum Theme {
    /// Profit, long bias and the Entry line — #10B981.
    static let profit = Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255)
    /// Loss and the Stop-Loss line — #EF4444.
    static let loss = Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255)
    /// The Target line — #3B82F6 (decision D11).
    static let target = Color(red: 59 / 255, green: 130 / 255, blue: 246 / 255)
    /// 1 pt hairline border used by every flat surface.
    static let border = Color.primary.opacity(0.12)
    /// Card and tile fill; adapts to dark mode.
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    /// Screen background behind cards; adapts to dark mode.
    static let canvas = Color(uiColor: .systemGroupedBackground)

    static let cornerRadius: CGFloat = 12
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

    /// Tint for a P&L value: green above zero, red below, secondary at exactly zero.
    static func pnlColor(_ value: Double) -> Color {
        if value > 0 { return profit }
        if value < 0 { return loss }
        return .secondary
    }
}
