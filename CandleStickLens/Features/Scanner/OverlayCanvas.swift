import SwiftUI
import UIKit

/// One horizontal line on the overlay. `unitY` may fall outside 0…1 when its price is off the visible chart;
/// the canvas then pins the line to the nearest edge and marks its badge with an arrow.
nonisolated struct OverlayLine: Identifiable, Sendable {
    let kind: LineKind
    let unitY: Double
    let color: Color
    let badge: String
    let isDashed: Bool

    var id: LineKind { kind }
}

/// The chart image with draggable Entry / Stop-loss / Target (or calibration) lines and live ₹ badges.
///
/// Positions are recomputed from unit image space on every layout pass through the image's aspect-fit rect
/// (CLAUDE.md → Coordinate Spaces), so lines stay on their prices across rotation, resizing, and tall or wide
/// screenshots. Nothing is cached in view points.
struct OverlayCanvas: View {
    let image: UIImage
    let lines: [OverlayLine]
    var onDrag: (LineKind, Double) -> Void
    var onDragEnded: () -> Void = {}
    /// `+1` moves a line up one step (a ₹0.05 tick for trade lines), `-1` down.
    var onNudge: (LineKind, Int) -> Void = { _, _ in }

    @State private var activeLine: LineKind?
    @State private var isDragging = false
    @State private var grabs = 0

    var body: some View {
        GeometryReader { proxy in
            let rect = OverlayGeometry.fittedRect(imageSize: image.size, in: proxy.size)
            ZStack(alignment: .topLeading) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .accessibilityLabel("Chart screenshot")
                Canvas { context, _ in
                    drawZones(in: &context, rect: rect)
                    drawLines(in: &context, rect: rect)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                ForEach(lines) { line in
                    badge(for: line, in: rect)
                }
            }
            // The ZStack spans the whole proxy from the top-left, so `.local` drag locations share the
            // coordinate space that `fittedRect` was computed in.
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(dragGesture(in: rect))
        }
        .sensoryFeedback(.selection, trigger: grabs)
    }

    // MARK: Drawing

    /// Light zones: entry↔stop-loss in loss red, entry↔target in profit green, both at 8%.
    private func drawZones(in context: inout GraphicsContext, rect: CGRect) {
        guard rect.height > 0, let entry = lines.first(where: { $0.kind == .entry }) else { return }
        for (kind, tint) in [(LineKind.stopLoss, Theme.loss), (LineKind.target, Theme.profit)] {
            guard let other = lines.first(where: { $0.kind == kind }) else { continue }
            let top = min(pinnedViewY(entry.unitY, in: rect), pinnedViewY(other.unitY, in: rect))
            let bottom = max(pinnedViewY(entry.unitY, in: rect), pinnedViewY(other.unitY, in: rect))
            let zone = CGRect(x: rect.minX, y: top, width: rect.width, height: bottom - top)
            context.fill(Path(zone), with: .color(tint.opacity(0.08)))
        }
    }

    /// 1.5 pt lines drawn only across the image; target and calibration lines are dashed.
    private func drawLines(in context: inout GraphicsContext, rect: CGRect) {
        guard rect.height > 0 else { return }
        for line in lines {
            let y = pinnedViewY(line.unitY, in: rect)
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
            context.stroke(
                path,
                with: .color(line.color),
                style: StrokeStyle(lineWidth: 1.5, dash: line.isDashed ? [6, 4] : [])
            )
        }
    }

    private func pinnedViewY(_ unitY: Double, in rect: CGRect) -> CGFloat {
        OverlayGeometry.viewY(unitY: min(max(unitY, 0), 1), in: rect)
    }

    // MARK: Badges

    /// Trade badges sit on the trailing edge (over the price axis, as charting apps do). Calibration badges sit on
    /// the leading edge so the axis labels the user is reading off the chart stay visible.
    private func badge(for line: OverlayLine, in rect: CGRect) -> some View {
        let arrow = line.unitY < 0 ? "▲ " : (line.unitY > 1 ? "▼ " : "")
        let y = min(max(pinnedViewY(line.unitY, in: rect), rect.minY + 12), rect.maxY - 12)
        let isLeading = line.kind == .calibrationUpper || line.kind == .calibrationLower
        return Text(arrow + line.badge)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(line.color)
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, 3)
            .background(Capsule().fill(Theme.surface))
            .overlay(Capsule().strokeBorder(line.color, lineWidth: Theme.borderWidth))
            .fixedSize()
            .padding(isLeading ? .leading : .trailing, Theme.Spacing.xs)
            .frame(width: max(rect.width, 0), alignment: isLeading ? .leading : .trailing)
            .position(x: rect.midX, y: y)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(line.kind.title), \(line.badge)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: onNudge(line.kind, 1)
                case .decrement: onNudge(line.kind, -1)
                @unknown default: break
                }
            }
    }

    // MARK: Gesture

    private func dragGesture(in rect: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    activeLine = grabbedLine(at: value.startLocation, in: rect)
                    if activeLine != nil { grabs += 1 }
                }
                guard let activeLine else { return }
                onDrag(activeLine, OverlayGeometry.unitY(viewY: value.location.y, in: rect))
            }
            .onEnded { _ in
                if activeLine != nil { onDragEnded() }
                activeLine = nil
                isDragging = false
            }
    }

    /// The line under a touch that starts over the image. Touches in the letterbox bars beside the image grab
    /// nothing; a hit-radius margin above and below lets lines pinned to an edge still be grabbed.
    private func grabbedLine(at point: CGPoint, in rect: CGRect) -> LineKind? {
        guard rect.insetBy(dx: 0, dy: -OverlayGeometry.hitRadius).contains(point) else { return nil }
        let candidates = lines.map { (kind: $0.kind, unitY: min(max($0.unitY, 0), 1)) }
        return OverlayGeometry.nearestLine(toViewY: point.y, candidates: candidates, in: rect)
    }
}
