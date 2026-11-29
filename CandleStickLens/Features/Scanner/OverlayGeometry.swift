import CoreGraphics
import Foundation

/// The kinds of horizontal line on the scanner overlay.
nonisolated enum LineKind: Hashable, Sendable {
    case entry, stopLoss, target, calibrationUpper, calibrationLower

    /// Visible and spoken name.
    var title: String {
        switch self {
        case .entry: "Entry"
        case .stopLoss: "Stop-loss"
        case .target: "Target"
        case .calibrationUpper: "Upper reference"
        case .calibrationLower: "Lower reference"
        }
    }
}

/// Pure overlay coordinate math (CLAUDE.md → Coordinate Spaces).
///
/// Unit image space ↔ view points always goes through the aspect-fit rect of the image — never the container
/// height — because tall Kite and wide TradingView screenshots leave different letterbox bars.
nonisolated enum OverlayGeometry {
    /// Half of the 44 pt touch band around a line.
    static let hitRadius: CGFloat = 22

    /// Aspect-fit rect of `imageSize`, centred in `container`; `.zero` for degenerate sizes.
    static func fittedRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else {
            return .zero
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(
            x: (container.width - size.width) / 2,
            y: (container.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }

    static func viewY(unitY: Double, in rect: CGRect) -> CGFloat {
        rect.minY + CGFloat(unitY) * rect.height
    }

    /// The unit image Y under `viewY`, clamped to 0…1.
    static func unitY(viewY: CGFloat, in rect: CGRect) -> Double {
        guard rect.height > 0 else { return 0 }
        return min(max(Double((viewY - rect.minY) / rect.height), 0), 1)
    }

    /// The candidate line closest to `viewY` within `hitRadius` points, or `nil`.
    static func nearestLine(
        toViewY viewY: CGFloat,
        candidates: [(kind: LineKind, unitY: Double)],
        in rect: CGRect,
        hitRadius: CGFloat = hitRadius
    ) -> LineKind? {
        var best: (kind: LineKind, distance: CGFloat)?
        for candidate in candidates {
            let distance = abs(Self.viewY(unitY: candidate.unitY, in: rect) - viewY)
            guard distance <= hitRadius else { continue }
            if let current = best, current.distance <= distance { continue }
            best = (candidate.kind, distance)
        }
        return best?.kind
    }
}
