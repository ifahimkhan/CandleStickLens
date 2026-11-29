import Charts
import SwiftUI

/// A horizontal price level drawn across the chart — a trade's entry, stop-loss or target.
struct ChartLevel: Identifiable, Equatable {
    let title: String
    let price: Double
    let color: Color

    var id: String { title }
}

/// Daily candlesticks with Swift Charts. The x axis is the bar index, so weekends and holidays leave no gaps; labels
/// show the dates. Level lines are drawn only for levels that exist (D17).
struct CandleChartView: View {
    let bars: [DailyBar]
    var levels: [ChartLevel] = []

    private var priceDomain: ClosedRange<Double> {
        let prices = bars.flatMap { [$0.low, $0.high] } + levels.map(\.price)
        guard let low = prices.min(), let high = prices.max(), high > low else {
            let price = bars.last?.close ?? 100
            return (price * 0.95)...(price * 1.05)
        }
        let padding = (high - low) * 0.06
        return (low - padding)...(high + padding)
    }

    /// Keeps a doji (open == close) visible as a thin bar.
    private var minimumBodyHeight: Double { (priceDomain.upperBound - priceDomain.lowerBound) * 0.004 }

    /// About five date labels, counted back from the newest bar.
    private var labelledIndices: [Double] {
        guard !bars.isEmpty else { return [] }
        let step = max(1, bars.count / 5)
        return stride(from: bars.count - 1, through: 0, by: -step).map(Double.init).reversed()
    }

    var body: some View {
        Chart {
            ForEach(Array(bars.enumerated()), id: \.offset) { index, bar in
                let tint = bar.close >= bar.open ? Theme.profit : Theme.loss
                let bodyLow = min(bar.open, bar.close)
                RuleMark(
                    x: .value("Day", Double(index)),
                    yStart: .value("Low", bar.low),
                    yEnd: .value("High", bar.high)
                )
                .lineStyle(StrokeStyle(lineWidth: 1))
                .foregroundStyle(tint)
                RectangleMark(
                    xStart: .value("Day", Double(index) - 0.35),
                    xEnd: .value("Day", Double(index) + 0.35),
                    yStart: .value("Open", bodyLow),
                    yEnd: .value("Close", max(max(bar.open, bar.close), bodyLow + minimumBodyHeight))
                )
                .foregroundStyle(tint)
            }
            ForEach(levels) { level in
                RuleMark(y: .value(level.title, level.price))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .foregroundStyle(level.color)
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        Text("\(level.title) \(INRFormat.currency(level.price))")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(level.color)
                    }
            }
        }
        .chartXScale(domain: -0.75...(Double(max(bars.count, 1)) - 0.25))
        .chartYScale(domain: priceDomain)
        .chartXAxis {
            AxisMarks(values: labelledIndices) { value in
                AxisGridLine().foregroundStyle(Theme.border)
                AxisValueLabel {
                    if let index = value.as(Double.self).map({ Int($0.rounded()) }), bars.indices.contains(index) {
                        Text(MarketCalendar.text(bars[index].date))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 5)) { value in
                AxisGridLine().foregroundStyle(Theme.border)
                AxisValueLabel {
                    if let price = value.as(Double.self) {
                        Text(price.formatted(.number.precision(.fractionLength(0...2)).locale(INRFormat.locale)))
                            .monospacedDigit()
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        guard let first = bars.first, let last = bars.last,
              let low = bars.map(\.low).min(), let high = bars.map(\.high).max()
        else { return "No daily prices" }
        return "Daily candles from \(MarketCalendar.text(first.date)) to \(MarketCalendar.text(last.date, withYear: true)). "
            + "Last close \(INRFormat.currency(last.close)), range \(INRFormat.currency(low)) to \(INRFormat.currency(high))."
    }
}

#Preview {
    CandleChartView(
        bars: PreviewMarketData.dataset.recentBars(for: "SUZLON", limit: 90),
        levels: [
            ChartLevel(title: "Target", price: 54.75, color: Theme.target),
            ChartLevel(title: "Entry", price: 52.35, color: Theme.profit),
            ChartLevel(title: "SL", price: 51.15, color: Theme.loss),
        ]
    )
    .frame(height: 260)
    .padding()
}
