import CoreGraphics
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Failures in the chart-image pipeline. Messages are user-facing.
nonisolated enum VisionPipelineError: LocalizedError, Equatable {
    case unreadableImage
    case recognitionFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadableImage:
            "That image couldn't be read. Try another screenshot."
        case let .recognitionFailed(reason):
            "Text recognition failed: \(reason)"
        }
    }
}

/// A decoded chart screenshot, upright and ready for display, OCR and storage.
nonisolated struct DecodedChart: Sendable {
    /// Upright, at most 2048 px on the long edge.
    let displayImage: UIImage
    /// Upright at full resolution — small axis labels need every pixel.
    let ocrImage: CGImage
    /// JPEG (quality 0.8) of the display image, for `PaperTrade.chartImageData`.
    let jpegData: Data
    /// Pixel size of `ocrImage`.
    let pixelSize: CGSize
}

/// Image preparation for the scanner.
///
/// `decode` is the off-main path and uses ImageIO only. The `UIImage` helpers use UIKit's renderer, whose
/// default format reads the main screen's configuration, so they are main-actor only.
nonisolated enum ImagePreprocessor {
    static let maxDisplayLongEdge: CGFloat = 2048
    static let jpegQuality: CGFloat = 0.8

    // MARK: Off-main decode (ImageIO)

    /// Decodes screenshot data into an upright full-resolution `CGImage` for OCR, an upright display copy
    /// (≤ 2048 px) and that copy's JPEG. ImageIO applies the EXIF orientation while decoding.
    @concurrent
    static func decode(_ data: Data) async throws -> DecodedChart {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0
        else { throw VisionPipelineError.unreadableImage }

        let longEdge = max(width, height)
        guard let ocrImage = uprightImage(from: source, maxPixelSize: longEdge),
              let displayImage = uprightImage(from: source, maxPixelSize: min(longEdge, Int(maxDisplayLongEdge))),
              let jpegData = encodeJPEG(displayImage, quality: jpegQuality)
        else { throw VisionPipelineError.unreadableImage }
        try Task.checkCancellation()

        return DecodedChart(
            displayImage: UIImage(cgImage: displayImage),
            ocrImage: ocrImage,
            jpegData: jpegData,
            pixelSize: CGSize(width: ocrImage.width, height: ocrImage.height)
        )
    }

    private static func uprightImage(from source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            // Without this, ImageIO may hand back a JPEG's tiny embedded EXIF thumbnail.
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func encodeJPEG(_ image: CGImage, quality: CGFloat) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return nil }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            // Transparent pixels in PNG crops would otherwise turn black.
            kCGImageDestinationBackgroundColor: CGColor(gray: 1, alpha: 1),
        ]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    // MARK: Main-actor UIImage helpers (UIKit renderer)

    /// Redraws `image` upright when its orientation isn't `.up`, so pixel rows match what the user sees.
    @MainActor
    static func normalizedOrientation(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        return render(image, pixelSize: pixelSize(of: image))
    }

    /// Scales `image` down so its long edge is at most `maxLongEdge` pixels; smaller images are returned as-is.
    @MainActor
    static func downscaled(_ image: UIImage, maxLongEdge: CGFloat = maxDisplayLongEdge) -> UIImage {
        let size = pixelSize(of: image)
        let longEdge = max(size.width, size.height)
        guard longEdge > maxLongEdge else { return image }
        let factor = maxLongEdge / longEdge
        let target = CGSize(width: (size.width * factor).rounded(), height: (size.height * factor).rounded())
        return render(image, pixelSize: target)
    }

    /// JPEG of the downscaled image — the format stored in `PaperTrade.chartImageData`.
    @MainActor
    static func jpegData(_ image: UIImage, quality: CGFloat = jpegQuality) -> Data? {
        downscaled(image).jpegData(compressionQuality: quality)
    }

    /// Draws `image` (respecting its orientation) into a bitmap of exactly `pixelSize` pixels.
    @MainActor
    private static func render(_ image: UIImage, pixelSize: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = 1
        return UIGraphicsImageRenderer(size: pixelSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: pixelSize))
        }
    }

    private static func pixelSize(of image: UIImage) -> CGSize {
        CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }
}
