# Prompt 4 — Vision Pipeline: Price-Axis OCR, Calibration, Pattern Stub

> **Before starting**: Read `CLAUDE.md` (Coordinate Spaces, Vision Pipeline, Concurrency Rules, D13).
> Do not proceed without it.

---

## Role

You are a senior iOS computer-vision engineer (Vision, CoreGraphics, Core Image, Swift 6 concurrency). You are
working inside an existing project. Preserve the architecture. Make only the changes described below.

---

## Goal

From a chart screenshot the app can (a) build a `PriceScale` mapping unit-image Y ↔ ₹ price from OCR'd
right-axis ticks, (b) fall back to a manual two-point calibration, (c) list OCR'd price candidates for LTP
entry, and (d) run a CoreML-ready pattern-detector stub — all off the main actor, all pure math testable.

---

## Context Snapshot

- Depends only on prompt 1 (no SwiftData here). CLAUDE.md → Coordinate Spaces + Vision Pipeline hold the
  authoritative formulas and thresholds — implement them exactly.
- Verified 2026-11-29: `VNRecognizeTextRequest` is not deprecated (never pin Revision1/2); `@concurrent` funcs run
  off main and compile at iOS 17.0; `CGImage` is `@unchecked Sendable` and `UIImage` is `NS_SWIFT_SENDABLE`;
  Vision OCR is far too slow for unit tests (46 s / 204 s for one small image on simulators).
- A verified fit fixture: ticks 1240/1230/1220/1210/1200 at unitY 0.10/0.25/0.40/0.55/0.70, plus the axis
  last-price label 1226.35 at 0.30475, plus outliers (1226.35 at 0.02, 70 at 0.85, 30 at 0.95) → 6 inliers,
  `price(atUnitY: 0.40) = 1220`.
- Downstream: prompt 6 (Scanner) uses `ImagePreprocessor`, `PriceAxisOCR.detectScale`, `PriceScale.twoPoint`,
  `PatternTag`, `VisionPatternDetector`; prompt 5 uses `PriceAxisOCR.priceCandidates`; prompt 8 tests the pure parts.

---

## Task Breakdown

1. **Inspect first** — read CLAUDE.md sections above and `Core/Formatting/INRFormat.swift`. Confirm `Core/Vision/`
   does not exist. Write nothing yet.
2. `Core/Vision/ImagePreprocessor.swift`
3. `Core/Vision/PriceScale.swift` (pure, no Vision import)
4. `Core/Vision/PriceAxisOCR.swift` (Vision runner)
5. `Core/Vision/PatternDetector.swift`
6. **Validate** — warning gate + unit tests clean. Mark prompt 4 `[x]` in CLAUDE.md and add a Change Log row.

---

## Detailed Requirements

### `ImagePreprocessor` — `nonisolated enum`
- `VisionPipelineError: LocalizedError` (`nonisolated`): `unreadableImage`, `recognitionFailed(String)`.
- `@MainActor` UIImage helpers (UIKit's renderer format reads main-screen state): `normalizedOrientation(_:)` redraws
  to `.up` with `UIGraphicsImageRenderer` (format scale 1) only when `imageOrientation != .up`.
- `downscaled(_ image: UIImage, maxLongEdge: CGFloat = 2048) -> UIImage`; `jpegData(_ image: UIImage, quality: 0.8) -> Data?`.
- `@concurrent static func decode(_ data: Data) async throws -> DecodedChart` — ImageIO only (thumbnails with
  `…FromImageAlways` + `…WithTransform`; JPEG on white): `displayImage` (upright, ≤ 2048 px), `ocrImage: CGImage`
  (upright, full resolution), `jpegData` (what `PaperTrade.chartImageData` stores), `pixelSize`.

### `PriceScale.swift` — all `nonisolated`, `Sendable`, `Equatable`, pure
- `struct AxisTick { var unitY: Double; var price: Double }`.
- `struct PriceScale { let slope: Double; let intercept: Double }` — `price(atUnitY:)`, `unitY(forPrice:)`;
  only constructible with `slope < 0` and finite values.
- `static func twoPoint(_ a: AxisTick, _ b: AxisTick) -> PriceScale?` — `nil` unless `|Δy| ≥ 0.05`, both prices
  > 0, and the upper point (smaller unitY) has the higher price.
- `struct PriceScaleFit { scale; inlierCount: Int; maxResidual: Double; span: Double }` and
  `static func fit(_ ticks: [AxisTick]) -> PriceScaleFit?`:
  for every pair with `|Δy| ≥ 0.05` and distinct prices build a two-point line; inliers satisfy
  `|tick.unitY − line.unitY(forPrice: tick.price)| ≤ 0.006`; keep the pair with most inliers (tie → smaller summed
  residual); least-squares refit price-on-unitY over the inliers; drop inliers whose residual > 0.004 and refit
  once more; accept only if inliers ≥ 3, slope < 0 and inlier span ≥ 0.25. O(n³) is fine for n ≤ 60.
  (Computed: a label 0.005 off the line survives consensus but leaves residual 0.00408 after the first refit —
  the trim pass keeps such a fit instead of rejecting it.)
- `enum PriceLabelParser { static func parse(_ raw: String) -> Double? }` — trim; strip `₹`, `,` and spaces; reject
  if any `:`, `%`, `+`, `-` or letter remains; accept `^\d{1,7}(\.\d{1,2})?$`; return the value only if > 0.
- `enum VisionGeometry` — `unitY(visionBox: CGRect, cropRect: CGRect, imageHeight: CGFloat) -> Double`
  = `(cropRect.minY + (1 − visionBox.midY) × cropRect.height) / imageHeight`; matching `unitX` for completeness.

### `PriceAxisOCR` — `nonisolated struct PriceAxisOCR: Sendable`
- `static let axisStripFraction = 0.18`.
- `@concurrent func detectScale(in image: CGImage) async throws -> PriceScaleFit?` — crop the rightmost 18 % at
  full height with `CGImage.cropping(to:)` (top-left pixel rect); OCR with `.accurate`,
  `usesLanguageCorrection = false`, `recognitionLanguages = ["en-US"]`; for each observation's top candidate:
  parser → `VisionGeometry.unitY` → `AxisTick`; return `PriceScale.fit(ticks)`. `nil` means "no reliable axis"
  (caller switches to manual calibration); throw only when Vision itself fails.
- `@concurrent func priceCandidates(in image: CGImage, near reference: Double?, limit: Int = 6) async throws -> [Double]` —
  OCR the whole image, parse, de-duplicate to paise; with a reference keep values within ±25 % sorted by
  distance, otherwise sort by recognition confidence.
- Run `VNImageRequestHandler(cgImage:orientation: .up).perform([request])` synchronously inside the concurrent
  func and read `request.results` — no completion-handler closures. Map observations to plain Sendable structs
  before returning. Call `try Task.checkCancellation()` before and after `perform`.

### `PatternDetector.swift`
- `nonisolated enum PatternTag: String, CaseIterable, Codable, Sendable, Identifiable` with raw values exactly
  `"Bullish Hammer"`, `"Bullish Engulfing"`, `"Channel Breakout"`, `"Morning Star"`, `"Custom Setup"`;
  `id = rawValue`; `systemImage` (SF Symbol) for chips.
- `nonisolated struct PatternDetection: Sendable, Equatable { let tag: PatternTag; let confidence: Double }`.
- `protocol PatternDetecting: Sendable { func detect(in image: CGImage) async throws -> [PatternDetection] }`.
- `nonisolated struct VisionPatternDetector: PatternDetecting`:
  - `let modelURL: URL?` — default `Bundle.main.url(forResource: "CandlePatternClassifier", withExtension: "mlmodelc")`
    (absent today); `var isModelAvailable: Bool`.
  - `detect(in:)` — the plain async requirement of a `nonisolated protocol`, handing off to a `@concurrent` helper —
    preprocess (downscale to 512 px long edge; grayscale + contrast via
    Core Image `CIColorControls`, saturation 0, contrast 1.2); with a model, load `VNCoreMLModel` inside the
    call, run `VNCoreMLRequest`, map `VNClassificationObservation.identifier` → `PatternTag(rawValue:)` keeping
    confidence ≥ 0.6, sorted desc; **without a model return `[]`** (D13 — never fabricate).

---

## Output Specification

| Action | File path | Contents |
|--------|-----------|----------|
| CREATE | `CandleStickLens/Core/Vision/ImagePreprocessor.swift` | orientation, downscale, JPEG, decode, errors |
| CREATE | `CandleStickLens/Core/Vision/PriceScale.swift` | `AxisTick`, `PriceScale`, fit, parser, `VisionGeometry` |
| CREATE | `CandleStickLens/Core/Vision/PriceAxisOCR.swift` | Vision text recognition runner |
| CREATE | `CandleStickLens/Core/Vision/PatternDetector.swift` | tags, protocol, CoreML-ready stub |
| MODIFY | `CLAUDE.md` | index status + Change Log row |

Show **only these files** in your output.

---

## Constraints

- Do NOT import Vision in `PriceScale.swift` — keep it pure so prompt 8 can test it.
- Do NOT add a CoreML model, network download, or SPM package; do NOT invent detections or confidence values.
- Do NOT use iOS 18+ Vision APIs (`RecognizeTextRequest` etc.) — deployment target is 17.0.
- Do NOT touch Storage, Math, Trading, Features, or `project.pbxproj`.
- Keep explanations to 2–3 sentences. If a threshold seems wrong for real screenshots, report it — don't silently change it.

---

## Success Criteria

- [ ] Warning gate prints only `** TEST BUILD SUCCEEDED **`; existing tests pass
- [ ] All Vision work runs in `@concurrent` funcs; no Vision call on the main actor
- [ ] `PriceScale.fit` on the verified fixture yields 6 inliers and price 1220 at unitY 0.40 (hand-check)
- [ ] `PriceScale.swift` has no Vision/UIKit import; parser rejects `10:15`, `1.2K`, `+1.25%`, `-3.40`
- [ ] Pattern stub returns `[]` with no bundled model

Show only changed/created files.
