import CoreGraphics
import Foundation
import Vision

/// Vision text recognition for chart screenshots. All recognition runs off the main actor.
nonisolated struct PriceAxisOCR: Sendable {
    /// The price axis sits in the rightmost 18% of a chart screenshot.
    static let axisStripFraction = 0.18

    init() {}

    /// Reads the right-hand price axis and fits a `PriceScale` to its labels.
    ///
    /// Returns `nil` when no reliable axis is found — the caller switches to manual two-point calibration.
    /// Throws only when Vision itself fails.
    @concurrent
    func detectScale(in image: CGImage) async throws -> PriceScaleFit? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let stripWidth = (width * Self.axisStripFraction).rounded(.up)
        let cropRect = CGRect(x: width - stripWidth, y: 0, width: stripWidth, height: height)
        guard let strip = image.cropping(to: cropRect) else { return nil }

        let ticks = try recognizeText(in: strip).compactMap { line -> AxisTick? in
            guard let price = PriceLabelParser.parse(line.text) else { return nil }
            let unitY = VisionGeometry.unitY(visionBox: line.boundingBox, cropRect: cropRect, imageHeight: height)
            return AxisTick(unitY: unitY, price: price)
        }
        return PriceScale.fit(ticks)
    }

    /// Prices read anywhere in `image`, for the user to pick an LTP from — never applied automatically.
    ///
    /// De-duplicated to paise. With a `reference` price, keeps values within ±25% sorted by distance from it;
    /// otherwise sorts by recognition confidence.
    @concurrent
    func priceCandidates(in image: CGImage, near reference: Double?, limit: Int = 6) async throws -> [Double] {
        var confidenceByPrice: [Double: Float] = [:]
        for line in try recognizeText(in: image) {
            guard let price = PriceLabelParser.parse(line.text) else { continue }
            let paise = (price * 100).rounded() / 100
            confidenceByPrice[paise] = max(confidenceByPrice[paise] ?? 0, line.confidence)
        }

        var candidates = Array(confidenceByPrice)
        if let reference, reference > 0 {
            candidates = candidates.filter { abs($0.key - reference) <= reference * 0.25 }
            candidates.sort { lhs, rhs in
                let left = abs(lhs.key - reference)
                let right = abs(rhs.key - reference)
                return left != right ? left < right : lhs.key < rhs.key
            }
        } else {
            candidates.sort { lhs, rhs in
                lhs.value != rhs.value ? lhs.value > rhs.value : lhs.key < rhs.key
            }
        }
        return candidates.prefix(max(limit, 0)).map(\.key)
    }

    /// One recognised line: its top candidate, that candidate's confidence, and the Vision bounding box
    /// (normalised to the analysed image, origin bottom-left).
    nonisolated private struct RecognizedLine: Sendable {
        let text: String
        let confidence: Float
        let boundingBox: CGRect
    }

    /// Runs `VNRecognizeTextRequest` synchronously on the calling (concurrent) executor.
    private func recognizeText(in image: CGImage) throws -> [RecognizedLine] {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]

        do {
            try VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
        } catch {
            throw VisionPipelineError.recognitionFailed(error.localizedDescription)
        }
        try Task.checkCancellation()

        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return RecognizedLine(
                text: candidate.string,
                confidence: candidate.confidence,
                boundingBox: observation.boundingBox
            )
        }
    }
}
