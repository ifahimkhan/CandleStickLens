import CoreGraphics
import Foundation
import Testing
@testable import CandleStickLens

/// Pure price-axis math only — Vision itself never runs in unit tests (CLAUDE.md: one OCR call takes 26–204 s on
/// the simulators).
@Suite("PriceAxisOCR pure math")
struct PriceAxisOCRTests {
    private let ticks: [AxisTick] = [
        AxisTick(unitY: 0.10, price: 1240), AxisTick(unitY: 0.25, price: 1230), AxisTick(unitY: 0.40, price: 1220),
        AxisTick(unitY: 0.55, price: 1210), AxisTick(unitY: 0.70, price: 1200),
    ]

    @Test("Two-point calibration maps unit Y ↔ price both ways")
    func twoPointCalibration() throws {
        let scale = try #require(PriceScale.twoPoint(AxisTick(unitY: 0.2, price: 120), AxisTick(unitY: 0.8, price: 60)))
        #expect(abs(scale.price(atUnitY: 0.5) - 90) < 1e-9)
        #expect(abs(scale.unitY(forPrice: 100) - 0.4) < 1e-9)
        for price in [60.0, 75.5, 90, 104.25, 120] {
            #expect(abs(scale.price(atUnitY: scale.unitY(forPrice: price)) - price) < 1e-9, "round trip \(price)")
        }
        let reversed = PriceScale.twoPoint(AxisTick(unitY: 0.8, price: 60), AxisTick(unitY: 0.2, price: 120))
        #expect(reversed == scale, "argument order does not matter")
    }

    @Test("Two-point calibration rejects close points and inverted prices")
    func twoPointRejections() {
        #expect(PriceScale.twoPoint(AxisTick(unitY: 0.20, price: 120), AxisTick(unitY: 0.22, price: 60)) == nil)
        #expect(PriceScale.twoPoint(AxisTick(unitY: 0.2, price: 60), AxisTick(unitY: 0.8, price: 120)) == nil)
        #expect(PriceScale.twoPoint(AxisTick(unitY: 0.2, price: 100), AxisTick(unitY: 0.8, price: 100)) == nil)
    }

    @Test("Fit keeps the axis ticks and the last-price label, drops header and RSI outliers")
    func fitIgnoresOutliers() throws {
        let labels = ticks + [
            AxisTick(unitY: 0.30475, price: 1226.35), // last-price label: sits on the line
            AxisTick(unitY: 0.02, price: 1226.35),    // header LTP: outlier
            AxisTick(unitY: 0.85, price: 70),         // RSI pane: outliers
            AxisTick(unitY: 0.95, price: 30),
        ]
        let fit = try #require(PriceScale.fit(labels))
        #expect(fit.inlierCount == 6)
        #expect(abs(fit.scale.price(atUnitY: 0.40) - 1220) <= 0.01)
        #expect(fit.scale.slope < 0)
    }

    @Test("Fit trims a label 0.005 off the line instead of rejecting the whole axis")
    func fitTrimsNearMiss() throws {
        let fit = try #require(PriceScale.fit(ticks + [AxisTick(unitY: 0.480, price: 1215)]))
        #expect(fit.inlierCount == 5)
        #expect(abs(fit.scale.price(atUnitY: 0.40) - 1220) <= 0.01)
    }

    @Test("Fit returns nil for too few ticks, prices rising downward, or a narrow span")
    func fitRejections() {
        #expect(PriceScale.fit(Array(ticks.prefix(2))) == nil)
        #expect(PriceScale.fit(ticks.map { AxisTick(unitY: $0.unitY, price: 2_440 - $0.price) }) == nil)
        let narrow = [
            AxisTick(unitY: 0.40, price: 1220), AxisTick(unitY: 0.46, price: 1216), AxisTick(unitY: 0.52, price: 1212),
        ]
        #expect(PriceScale.fit(narrow) == nil)
    }

    @Test("Vision boxes (bottom-left origin, crop-relative) convert to unit image Y")
    func visionGeometry() {
        let box = CGRect(x: 0.1, y: 0.70, width: 0.5, height: 0.10) // midY 0.75
        let fullHeight = CGRect(x: 1640, y: 0, width: 360, height: 2000)
        let offset = CGRect(x: 1640, y: 400, width: 360, height: 1200)
        #expect(abs(VisionGeometry.unitY(visionBox: box, cropRect: fullHeight, imageHeight: 2000) - 0.25) < 1e-9)
        #expect(abs(VisionGeometry.unitY(visionBox: box, cropRect: offset, imageHeight: 2000) - 0.35) < 1e-9)
    }

    @Test("Price labels parse with ₹, commas and Indian grouping", arguments: [
        ("1,234.50", 1_234.5), ("₹52.35", 52.35), ("1,25,000", 125_000), (" 980 ", 980),
    ])
    func parserAccepts(raw: String, expected: Double) {
        #expect(PriceLabelParser.parse(raw) == expected)
    }

    @Test("Times, percentages, signed changes, suffixes and words are not prices", arguments: [
        "10:15", "1.2K", "+1.25%", "-3.40", "Nov", "",
    ])
    func parserRejects(raw: String) {
        #expect(PriceLabelParser.parse(raw) == nil)
    }

    @Test("The pattern stub never fabricates detections without a bundled model (D13)")
    func patternStub() async throws {
        #expect(VisionPatternDetector().isModelAvailable == false)
        let context = try #require(CGContext(
            data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 32))
        let image = try #require(context.makeImage())
        #expect(try await VisionPatternDetector(modelURL: nil).detect(in: image).isEmpty)
    }
}
