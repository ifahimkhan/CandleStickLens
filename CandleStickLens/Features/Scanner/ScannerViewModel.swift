import Foundation
import PhotosUI
import SwiftUI
import UIKit

/// Scanner state: the imported chart, its price scale (from OCR or manual calibration), the chosen pattern and the
/// Entry / Stop-loss / Target prices.
///
/// Trade lines are stored as prices only; the canvas derives their positions (CLAUDE.md → Coordinate Spaces).
/// Every stored price stays on the ₹0.05 grid (decision D12) and long-only ordering holds: SL < entry < target (D1).
@Observable
final class ScannerViewModel {
    enum Phase: Equatable {
        case empty
        case analyzing
        case needsCalibration
        case ready
        case failed(String)
    }

    /// ₹0.05 price tick (decision D12).
    static let tick = 0.05
    static let defaultEntryUnitY = 0.45
    static let defaultStopUnitY = 0.60
    static let defaultUpperCalibrationY = 0.30
    static let defaultLowerCalibrationY = 0.70
    /// VoiceOver step for calibration lines, in unit image space.
    static let calibrationNudge = 0.005

    var pickerItem: PhotosPickerItem?
    private(set) var decoded: DecodedChart?
    private(set) var phase: Phase = .empty
    private(set) var scaleFit: PriceScaleFit?
    private(set) var scale: PriceScale?
    private(set) var calibrationUpperY = defaultUpperCalibrationY
    private(set) var calibrationLowerY = defaultLowerCalibrationY
    var upperPriceText = ""
    var lowerPriceText = ""
    private(set) var calibrationError: String?
    private(set) var detections: [PatternDetection] = []
    var selectedPattern: PatternTag = .customSetup
    private(set) var entryPrice = 0.0
    private(set) var stopLoss = 0.0
    private(set) var targetPrice = 0.0
    private(set) var targetLinked = true
    private(set) var rrMultiplier = 2.0
    var draft: TradeDraft?

    private let ocr = PriceAxisOCR()
    private let detector = VisionPatternDetector()
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    var isDetectorAvailable: Bool { detector.isModelAvailable }

    var rewardToRisk: Double? {
        PositionSizer.rewardToRisk(entry: entryPrice, stopLoss: stopLoss, target: targetPrice)
    }

    /// Detected patterns first (most confident first), then the remaining tags.
    var chipPatterns: [PatternTag] {
        let detected = detections.map(\.tag)
        return detected + PatternTag.allCases.filter { !detected.contains($0) }
    }

    var canCancelCalibration: Bool { scale != nil && phase == .needsCalibration }

    // MARK: Import

    /// Imports a picked screenshot: decode → (OCR price scale ‖ pattern detection) → present.
    func load(_ item: PhotosPickerItem?) {
        loadTask?.cancel()
        guard let item else { return }
        resetChartState()
        phase = .analyzing

        // Copied before the child tasks, which must not touch main-actor state.
        let ocr = ocr
        let detector = detector
        loadTask = Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw VisionPipelineError.unreadableImage
                }
                let chart = try await ImagePreprocessor.decode(data)
                try Task.checkCancellation()
                decoded = chart // Show the image while the axis is being read.

                let image = chart.ocrImage
                async let fit = ocr.detectScale(in: image)
                async let found = detector.detect(in: image)
                let scaleFit: PriceScaleFit?
                do { scaleFit = try await fit } catch { scaleFit = nil } // OCR failure → manual calibration.
                let detections = (try? await found) ?? []              // Detection is optional.
                try Task.checkCancellation()
                present(chart, fit: scaleFit, detections: detections)
            } catch is CancellationError {
                // A newer import replaced this one, or the scanner was reset.
            } catch {
                decoded = nil
                phase = .failed(error.localizedDescription)
            }
        }
    }

    /// Shows a decoded chart. With a fit, default levels are placed; without one, the user calibrates manually.
    func present(_ chart: DecodedChart, fit: PriceScaleFit?, detections: [PatternDetection]) {
        decoded = chart
        self.detections = detections
        selectedPattern = detections.first?.tag ?? .customSetup
        scaleFit = fit
        if let fit {
            apply(fit.scale)
        } else {
            scale = nil
            beginCalibration()
        }
    }

    // MARK: Lines

    /// Moves a line to `unitY` (from a drag). Trade lines snap to the tick grid and keep SL < entry < target.
    func drag(_ kind: LineKind, toUnitY unitY: Double) {
        switch kind {
        case .calibrationUpper:
            calibrationUpperY = min(max(unitY, 0), calibrationLowerY - PriceScale.minimumSeparation)
        case .calibrationLower:
            calibrationLowerY = max(min(unitY, 1), calibrationUpperY + PriceScale.minimumSeparation)
        case .entry, .stopLoss, .target:
            guard let scale else { return }
            setPrice(kind, scale.price(atUnitY: unitY))
        }
    }

    /// One VoiceOver step: `+1` moves the line up — one tick higher in price, or a smaller unitY for calibration.
    func nudge(_ kind: LineKind, ticks: Int) {
        let step = Double(ticks)
        switch kind {
        case .entry: setPrice(.entry, entryPrice + step * Self.tick)
        case .stopLoss: setPrice(.stopLoss, stopLoss + step * Self.tick)
        case .target: setPrice(.target, targetPrice + step * Self.tick)
        case .calibrationUpper: drag(.calibrationUpper, toUnitY: calibrationUpperY - step * Self.calibrationNudge)
        case .calibrationLower: drag(.calibrationLower, toUnitY: calibrationLowerY - step * Self.calibrationNudge)
        }
    }

    func relinkTarget() {
        targetLinked = true
        updateLinkedTarget()
    }

    func setRRMultiplier(_ multiplier: Double) {
        guard multiplier.isFinite, multiplier > 0 else { return }
        rrMultiplier = multiplier
        updateLinkedTarget()
    }

    private func setPrice(_ kind: LineKind, _ price: Double) {
        switch kind {
        case .entry:
            var entry = max(price, stopLoss + Self.tick)
            if !targetLinked { entry = min(entry, targetPrice - Self.tick) }
            entryPrice = Money.snap(entry)
            updateLinkedTarget()
        case .stopLoss:
            stopLoss = Money.snap(max(Self.tick, min(price, entryPrice - Self.tick)))
            updateLinkedTarget()
        case .target:
            targetLinked = false
            targetPrice = Money.snap(max(price, entryPrice + Self.tick))
        case .calibrationUpper, .calibrationLower:
            break
        }
    }

    /// While linked, target = entry + rr × (entry − SL), on the tick grid.
    private func updateLinkedTarget() {
        guard targetLinked else { return }
        targetPrice = Money.snap(entryPrice + rrMultiplier * (entryPrice - stopLoss))
    }

    private func apply(_ scale: PriceScale) {
        self.scale = scale
        calibrationError = nil
        targetLinked = true
        entryPrice = Money.snap(scale.price(atUnitY: Self.defaultEntryUnitY))
        stopLoss = Money.snap(max(Self.tick, min(scale.price(atUnitY: Self.defaultStopUnitY), entryPrice - Self.tick)))
        updateLinkedTarget()
        phase = .ready
    }

    // MARK: Calibration

    /// Switches to manual two-point calibration, pre-filling prices from the current scale when there is one.
    func beginCalibration() {
        calibrationUpperY = Self.defaultUpperCalibrationY
        calibrationLowerY = Self.defaultLowerCalibrationY
        calibrationError = nil
        if let scale {
            upperPriceText = DecimalInput.text(Money.snap(scale.price(atUnitY: calibrationUpperY)))
            lowerPriceText = DecimalInput.text(Money.snap(scale.price(atUnitY: calibrationLowerY)))
        } else {
            upperPriceText = ""
            lowerPriceText = ""
        }
        phase = .needsCalibration
    }

    func cancelCalibration() {
        guard scale != nil else { return }
        calibrationError = nil
        phase = .ready
    }

    /// Applies the typed reference prices.
    func applyCalibration() {
        guard let upper = DecimalInput.parse(upperPriceText), let lower = DecimalInput.parse(lowerPriceText) else {
            calibrationError = "Enter a price for both reference lines."
            return
        }
        applyCalibration(upperPrice: upper, lowerPrice: lower)
    }

    func applyCalibration(upperPrice: Double, lowerPrice: Double) {
        guard let scale = PriceScale.twoPoint(
            AxisTick(unitY: calibrationUpperY, price: upperPrice),
            AxisTick(unitY: calibrationLowerY, price: lowerPrice)
        ) else {
            calibrationError = "The upper line needs the higher price, and both prices must be above ₹0."
            return
        }
        scaleFit = nil
        apply(scale)
    }

    // MARK: Overlay

    var overlayLines: [OverlayLine] {
        switch phase {
        case .needsCalibration:
            [
                OverlayLine(kind: .calibrationUpper, unitY: calibrationUpperY, color: .secondary,
                            badge: calibrationBadge(upperPriceText, fallback: "Upper reference"), isDashed: true),
                OverlayLine(kind: .calibrationLower, unitY: calibrationLowerY, color: .secondary,
                            badge: calibrationBadge(lowerPriceText, fallback: "Lower reference"), isDashed: true),
            ]
        case .ready:
            if let scale {
                [
                    OverlayLine(kind: .target, unitY: scale.unitY(forPrice: targetPrice), color: Theme.target,
                                badge: INRFormat.currency(targetPrice), isDashed: true),
                    OverlayLine(kind: .entry, unitY: scale.unitY(forPrice: entryPrice), color: Theme.profit,
                                badge: INRFormat.currency(entryPrice), isDashed: false),
                    OverlayLine(kind: .stopLoss, unitY: scale.unitY(forPrice: stopLoss), color: Theme.loss,
                                badge: INRFormat.currency(stopLoss), isDashed: false),
                ]
            } else {
                []
            }
        case .empty, .analyzing, .failed:
            []
        }
    }

    private func calibrationBadge(_ text: String, fallback: String) -> String {
        DecimalInput.parse(text).map { INRFormat.currency($0) } ?? fallback
    }

    // MARK: Trade hand-off

    /// The Scanner → OrderSheet hand-off; the order window sizes the quantity.
    func makeDraft() -> TradeDraft {
        TradeDraft(
            symbol: "",
            patternType: selectedPattern.rawValue,
            entryPrice: entryPrice,
            stopLoss: stopLoss,
            targetPrice: targetPrice,
            quantity: 0,
            notes: "",
            chartImageData: decoded?.jpegData
        )
    }

    func planTrade() {
        guard phase == .ready else { return }
        draft = makeDraft()
    }

    /// Clears everything, back to the empty scanner.
    func reset() {
        loadTask?.cancel()
        loadTask = nil
        pickerItem = nil
        resetChartState()
        phase = .empty
    }

    private func resetChartState() {
        decoded = nil
        scaleFit = nil
        scale = nil
        detections = []
        selectedPattern = .customSetup
        entryPrice = 0
        stopLoss = 0
        targetPrice = 0
        targetLinked = true
        draft = nil
        calibrationUpperY = Self.defaultUpperCalibrationY
        calibrationLowerY = Self.defaultLowerCalibrationY
        upperPriceText = ""
        lowerPriceText = ""
        calibrationError = nil
    }
}
