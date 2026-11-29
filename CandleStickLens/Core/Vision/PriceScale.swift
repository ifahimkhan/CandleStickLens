import CoreGraphics
import Foundation

/// One price-axis label: its vertical centre in unit image space (0 = top, 1 = bottom) and its ₹ price.
nonisolated struct AxisTick: Sendable, Equatable {
    var unitY: Double
    var price: Double
}

/// Linear map between unit image space and ₹ price: `price = slope × unitY + intercept`.
///
/// Prices rise towards the top of a chart, so `slope` is always negative. Pure math — no Vision or UIKit —
/// so it is fully unit-testable (CLAUDE.md → Coordinate Spaces).
nonisolated struct PriceScale: Sendable, Equatable {
    let slope: Double
    let intercept: Double

    /// `nil` unless both values are finite and `slope < 0`.
    init?(slope: Double, intercept: Double) {
        guard slope.isFinite, intercept.isFinite, slope < 0 else { return nil }
        self.slope = slope
        self.intercept = intercept
    }

    func price(atUnitY unitY: Double) -> Double {
        slope * unitY + intercept
    }

    func unitY(forPrice price: Double) -> Double {
        (price - intercept) / slope
    }

    // MARK: Manual two-point calibration

    /// Minimum vertical separation between calibration points or consensus pairs.
    static let minimumSeparation = 0.05

    /// Builds a scale from two reference prices. `nil` unless the points are at least 0.05 apart vertically,
    /// both prices are positive, and the upper point (smaller unitY) carries the higher price.
    static func twoPoint(_ a: AxisTick, _ b: AxisTick) -> PriceScale? {
        guard [a.unitY, a.price, b.unitY, b.price].allSatisfy(\.isFinite) else { return nil }
        let (upper, lower) = a.unitY < b.unitY ? (a, b) : (b, a)
        // Small epsilon: 0.35 − 0.30 evaluates to 0.0499999… in floating point.
        guard lower.unitY - upper.unitY >= minimumSeparation - 1e-9,
              upper.price > 0, lower.price > 0, upper.price > lower.price
        else { return nil }
        let slope = (lower.price - upper.price) / (lower.unitY - upper.unitY)
        return PriceScale(slope: slope, intercept: upper.price - slope * upper.unitY)
    }

    // MARK: Robust fit over OCR'd ticks

    /// Inlier tolerance for the consensus line, in unit image space.
    static let consensusTolerance = 0.006
    /// Inliers further than this from the first least-squares line are trimmed before the final refit.
    static let refitTolerance = 0.004
    static let minimumInliers = 3
    static let minimumSpan = 0.25

    /// Fits a scale to OCR'd axis labels, ignoring outliers such as the header LTP or RSI/volume pane scales.
    ///
    /// Consensus over every two-point line → least-squares refit on its inliers → trim inliers whose residual
    /// exceeds 0.004 → refit once more. Returns `nil` (→ manual calibration) unless at least 3 inliers remain,
    /// the slope is negative and the inliers span at least 0.25 of the image height.
    static func fit(_ ticks: [AxisTick]) -> PriceScaleFit? {
        let candidates = ticks.filter { $0.unitY.isFinite && $0.price.isFinite && $0.price > 0 }
        guard candidates.count >= minimumInliers else { return nil }

        var best: (inliers: [AxisTick], residual: Double)?
        for i in candidates.indices {
            for j in candidates.indices where j > i {
                guard let line = twoPoint(candidates[i], candidates[j]) else { continue }
                var inliers: [AxisTick] = []
                var residual = 0.0
                for tick in candidates {
                    let distance = abs(tick.unitY - line.unitY(forPrice: tick.price))
                    if distance <= consensusTolerance {
                        inliers.append(tick)
                        residual += distance
                    }
                }
                if let current = best,
                   inliers.count < current.inliers.count
                    || (inliers.count == current.inliers.count && residual >= current.residual) {
                    continue
                }
                best = (inliers, residual)
            }
        }

        guard let consensus = best, let firstFit = leastSquares(consensus.inliers) else { return nil }
        let trimmed = consensus.inliers.filter {
            abs($0.unitY - firstFit.unitY(forPrice: $0.price)) <= refitTolerance
        }
        guard trimmed.count >= minimumInliers, let scale = leastSquares(trimmed) else { return nil }

        let unitYs = trimmed.map(\.unitY)
        let span = (unitYs.max() ?? 0) - (unitYs.min() ?? 0)
        guard span >= minimumSpan else { return nil }

        let maxResidual = trimmed.map { abs($0.unitY - scale.unitY(forPrice: $0.price)) }.max() ?? 0
        return PriceScaleFit(scale: scale, inlierCount: trimmed.count, maxResidual: maxResidual, span: span)
    }

    /// Least-squares line of price on unitY; `nil` when degenerate or not downward-sloping.
    private static func leastSquares(_ ticks: [AxisTick]) -> PriceScale? {
        guard ticks.count >= 2 else { return nil }
        let count = Double(ticks.count)
        let meanY = ticks.reduce(0.0) { $0 + $1.unitY } / count
        let meanPrice = ticks.reduce(0.0) { $0 + $1.price } / count
        var covariance = 0.0
        var variance = 0.0
        for tick in ticks {
            let dy = tick.unitY - meanY
            covariance += dy * (tick.price - meanPrice)
            variance += dy * dy
        }
        guard variance > 0 else { return nil }
        let slope = covariance / variance
        return PriceScale(slope: slope, intercept: meanPrice - slope * meanY)
    }
}

/// The accepted result of `PriceScale.fit`.
nonisolated struct PriceScaleFit: Sendable, Equatable {
    let scale: PriceScale
    let inlierCount: Int
    /// Largest |unitY − scale.unitY(forPrice:)| over the inliers.
    let maxResidual: Double
    /// Vertical extent of the inliers in unit image space.
    let span: Double
}

/// Parses OCR'd price labels.
nonisolated enum PriceLabelParser {
    /// `"1,234.50"` → 1234.5, `"₹52.35"` → 52.35, `"1,25,000"` → 125000. Returns `nil` for times (`10:15`),
    /// percentages, signed changes, suffixed volumes (`1.2K`), words, and non-positive values.
    static func parse(_ raw: String) -> Double? {
        let cleaned = raw.filter { !$0.isWhitespace && $0 != "," && $0 != "₹" }
        guard cleaned.range(of: "^[0-9]{1,7}(\\.[0-9]{1,2})?$", options: .regularExpression) != nil,
              let value = Double(cleaned), value > 0
        else { return nil }
        return value
    }
}

/// Converts Vision bounding boxes into unit image space.
nonisolated enum VisionGeometry {
    /// Vision boxes are normalised to the analysed (cropped) image with a bottom-left origin; `cropRect` is in
    /// top-left pixel coordinates of the full image, as `CGImage.cropping(to:)` uses.
    static func unitY(visionBox: CGRect, cropRect: CGRect, imageHeight: CGFloat) -> Double {
        guard imageHeight > 0 else { return .nan }
        return Double((cropRect.minY + (1 - visionBox.midY) * cropRect.height) / imageHeight)
    }

    static func unitX(visionBox: CGRect, cropRect: CGRect, imageWidth: CGFloat) -> Double {
        guard imageWidth > 0 else { return .nan }
        return Double((cropRect.minX + visionBox.midX * cropRect.width) / imageWidth)
    }
}
