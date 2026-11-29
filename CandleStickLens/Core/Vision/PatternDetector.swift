import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreML
import Foundation
import Vision

/// Candlestick setups a trade can be tagged with. Raw values are stored in `PaperTrade.patternType`.
nonisolated enum PatternTag: String, CaseIterable, Codable, Sendable, Identifiable {
    case bullishHammer = "Bullish Hammer"
    case bullishEngulfing = "Bullish Engulfing"
    case channelBreakout = "Channel Breakout"
    case morningStar = "Morning Star"
    case customSetup = "Custom Setup"

    var id: String { rawValue }

    /// SF Symbol for pattern chips.
    var systemImage: String {
        switch self {
        case .bullishHammer: "hammer"
        case .bullishEngulfing: "rectangle.stack"
        case .channelBreakout: "arrow.up.right"
        case .morningStar: "sun.horizon"
        case .customSetup: "slider.horizontal.3"
        }
    }
}

/// A pattern reported by a detector, with the model's confidence (0…1).
nonisolated struct PatternDetection: Sendable, Equatable {
    let tag: PatternTag
    let confidence: Double
}

/// Anything that can suggest pattern tags for a chart image.
nonisolated protocol PatternDetecting: Sendable {
    func detect(in image: CGImage) async throws -> [PatternDetection]
}

/// Vision/CoreML-ready pattern detector.
///
/// No model ships today, so `detect` returns `[]` and the user always picks the pattern (decision D13).
/// Bundle a compiled `CandlePatternClassifier.mlmodelc` whose class labels are `PatternTag` raw values to
/// enable suggestions — nothing else needs to change.
nonisolated struct VisionPatternDetector: PatternDetecting {
    static let modelResourceName = "CandlePatternClassifier"
    static let minimumConfidence = 0.6
    static let preprocessedLongEdge: CGFloat = 512

    let modelURL: URL?

    init(modelURL: URL? = Bundle.main.url(
        forResource: VisionPatternDetector.modelResourceName, withExtension: "mlmodelc"
    )) {
        self.modelURL = modelURL
    }

    var isModelAvailable: Bool { modelURL != nil }

    func detect(in image: CGImage) async throws -> [PatternDetection] {
        try await Self.classify(image, modelURL: modelURL)
    }

    /// Preprocesses, then classifies with the bundled model. Without a model there are no detections —
    /// never fabricated.
    @concurrent
    private static func classify(_ image: CGImage, modelURL: URL?) async throws -> [PatternDetection] {
        try Task.checkCancellation()
        let prepared = preprocess(image)
        guard let modelURL else { return [] }
        guard let prepared else { throw VisionPipelineError.unreadableImage }

        let request = VNCoreMLRequest(model: try VNCoreMLModel(for: MLModel(contentsOf: modelURL)))
        request.imageCropAndScaleOption = .scaleFit
        do {
            try VNImageRequestHandler(cgImage: prepared, orientation: .up).perform([request])
        } catch {
            throw VisionPipelineError.recognitionFailed(error.localizedDescription)
        }
        try Task.checkCancellation()

        let observations = request.results as? [VNClassificationObservation] ?? []
        return observations
            .compactMap { observation -> PatternDetection? in
                let confidence = Double(observation.confidence)
                guard confidence >= minimumConfidence,
                      let tag = PatternTag(rawValue: observation.identifier)
                else { return nil }
                return PatternDetection(tag: tag, confidence: confidence)
            }
            .sorted { $0.confidence > $1.confidence }
    }

    /// Downscales to 512 px on the long edge, then grayscale with contrast 1.2 via `CIColorControls`.
    static func preprocess(_ image: CGImage) -> CGImage? {
        let input = CIImage(cgImage: image)
        let longEdge = max(input.extent.width, input.extent.height)
        guard longEdge > 0 else { return nil }

        let scaler = CIFilter.lanczosScaleTransform()
        scaler.inputImage = input
        scaler.scale = Float(min(1, preprocessedLongEdge / longEdge))
        scaler.aspectRatio = 1

        let controls = CIFilter.colorControls()
        controls.inputImage = scaler.outputImage
        controls.saturation = 0
        controls.contrast = 1.2

        guard let output = controls.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent.integral)
    }
}
