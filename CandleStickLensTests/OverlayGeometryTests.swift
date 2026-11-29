import CoreGraphics
import Foundation
import Testing
@testable import CandleStickLens

/// Plain (nonisolated) suite — compiling at all also proves `OverlayGeometry` is `nonisolated`.
@Suite("OverlayGeometry")
struct OverlayGeometryTests {
    @Test("Aspect-fit rects for tall Kite and wide TradingView screenshots")
    func fittedRects() {
        let tall = OverlayGeometry.fittedRect(imageSize: CGSize(width: 1179, height: 2556), in: CGSize(width: 390, height: 600))
        #expect(abs(tall.minX - 56.62) <= 0.01)
        #expect(abs(tall.minY - 0) <= 0.01)
        #expect(abs(tall.width - 276.76) <= 0.01)
        #expect(abs(tall.height - 600) <= 0.01)
        let wide = OverlayGeometry.fittedRect(imageSize: CGSize(width: 1920, height: 1080), in: CGSize(width: 390, height: 600))
        #expect(wide == CGRect(x: 0, y: 190.3125, width: 390, height: 219.375))
        #expect(OverlayGeometry.fittedRect(imageSize: .zero, in: CGSize(width: 10, height: 10)) == .zero)
    }

    @Test("Unit Y ↔ view Y goes through the fitted rect and clamps to 0…1")
    func viewAndUnitY() {
        let wide = CGRect(x: 0, y: 190.3125, width: 390, height: 219.375)
        let tall = CGRect(x: 56.62, y: 0, width: 276.76, height: 600)
        #expect(abs(OverlayGeometry.viewY(unitY: 0.5, in: wide) - 300) < 1e-9)
        #expect(abs(OverlayGeometry.viewY(unitY: 0.25, in: tall) - 150) < 1e-9)
        #expect(OverlayGeometry.unitY(viewY: 0, in: wide) == 0)
        #expect(OverlayGeometry.unitY(viewY: 600, in: wide) == 1)
        #expect(abs(OverlayGeometry.unitY(viewY: OverlayGeometry.viewY(unitY: 0.37, in: wide), in: wide) - 0.37) < 1e-9)
    }

    @Test("nearestLine picks the closest line within 22 pt and nothing outside it")
    func nearestLine() {
        let rect = CGRect(x: 0, y: 0, width: 400, height: 1000)
        let lines: [(kind: LineKind, unitY: Double)] = [(.entry, 0.45), (.stopLoss, 0.60), (.target, 0.15)]
        #expect(OverlayGeometry.nearestLine(toViewY: 460, candidates: lines, in: rect) == .entry)
        #expect(OverlayGeometry.nearestLine(toViewY: 580, candidates: lines, in: rect) == .stopLoss)
        #expect(OverlayGeometry.nearestLine(toViewY: 523, candidates: lines, in: rect) == nil)
        #expect(OverlayGeometry.nearestLine(toViewY: 300, candidates: lines, in: rect) == nil)
    }
}

/// Scanner line logic on the synthetic wide chart (axis ₹1,240 … ₹1,200 at unitY 0.10 … 0.70).
@MainActor
@Suite("ScannerViewModel lines")
struct ScannerViewModelLineTests {
    let model: ScannerViewModel

    init() throws {
        model = ScannerPreviewChart.model(size: ScannerPreviewChart.wideSize)
        try #require(model.phase == .ready)
    }

    @Test("Default levels sit at unitY 0.45 / 0.60 with a linked 1:2 target")
    func defaults() {
        #expect(model.scaleFit?.inlierCount == 5)
        #expect(Money.isApproximatelyEqual(model.entryPrice, 1_216.65))
        #expect(Money.isApproximatelyEqual(model.stopLoss, 1_206.65))
        #expect(Money.isApproximatelyEqual(model.targetPrice, 1_236.65))
        #expect(model.targetLinked)
    }

    @Test("Dragging the stop-loss above entry clamps it one tick below; the linked target follows")
    func stopLossClamp() {
        model.drag(.stopLoss, toUnitY: 0.30)
        #expect(Money.isApproximatelyEqual(model.stopLoss, 1_216.60))
        #expect(Money.isApproximatelyEqual(model.targetPrice, 1_216.75))
    }

    @Test("Dragging the target unlinks it; entry then stops below it; relink recomputes")
    func unlinkClampRelink() {
        model.drag(.target, toUnitY: 0.10)
        #expect(Money.isApproximatelyEqual(model.targetPrice, 1_240.00))
        #expect(!model.targetLinked)
        model.drag(.entry, toUnitY: 0.05)
        #expect(Money.isApproximatelyEqual(model.entryPrice, 1_239.95))
        model.relinkTarget()
        #expect(model.targetLinked)
        #expect(Money.isApproximatelyEqual(model.targetPrice, 1_306.55))
    }

    @Test("A VoiceOver step moves a line one ₹0.05 tick")
    func nudge() {
        model.nudge(.entry, ticks: 1)
        #expect(Money.isApproximatelyEqual(model.entryPrice, 1_216.70))
        #expect(Money.isApproximatelyEqual(model.targetPrice, 1_236.80))
    }

    @Test("Manual calibration rejects inverted prices, then applies valid ones")
    func calibration() {
        model.beginCalibration()
        #expect(model.phase == .needsCalibration)
        model.upperPriceText = "1,200"
        model.lowerPriceText = "1,240"
        model.applyCalibration()
        #expect(model.phase == .needsCalibration)
        #expect(model.calibrationError != nil)
        model.upperPriceText = "1,226.65"
        model.lowerPriceText = "1,200"
        model.applyCalibration()
        #expect(model.phase == .ready)
        #expect(model.scaleFit == nil)
    }
}
