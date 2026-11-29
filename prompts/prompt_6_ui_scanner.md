# Prompt 6 — Scanner UI: Import, Calibrate, OverlayCanvas

> **Before starting**: Read `CLAUDE.md` (Coordinate Spaces, Vision Pipeline, Design System, D1, D11–D13).
> Do not proceed without it.

---

## Role

You are a senior SwiftUI engineer specialising in gesture-driven canvases and coordinate math. You are working
inside an existing project. Preserve the architecture. Make only the changes described below.

---

## Goal

In the Scanner tab a user imports a chart screenshot, gets an OCR price scale (or calibrates manually with two
points), picks a pattern, drags Entry / Stop-Loss / Target lines with live ₹ badges, and opens
`TradeActionSheet` with a filled `TradeDraft` — with lines landing on the correct prices for any screenshot
aspect ratio (tall Kite mobile ≈ 9:19.5, wide TradingView 16:9).

---

## Context Snapshot

- Uses (do not modify): `ImagePreprocessor.decode`, `PriceAxisOCR.detectScale`, `PriceScale` (+ `twoPoint`),
  `AxisTick`, `PatternTag`, `VisionPatternDetector` (prompt 4); `Money.snap`, `TradeDraft` (3);
  `TradeActionSheet(draft:onExecuted:)` (5); `Theme`, `flatCard`, `Pill`, `INRFormat` (1).
- CLAUDE.md → Coordinate Spaces is authoritative: line state is **prices**; geometry is unit image space →
  aspect-fit rect → view points. Never derive positions from the container height.
- Verified geometry fixtures (prompt 8 tests them): image 1179×2556 in container 390×600 → fitted rect
  (56.62, 0, 276.76, 600); image 1920×1080 in 390×600 → (0, 190.3125, 390, 219.375), where unitY 0.5 → viewY 300.
- `RootTabView` shows a Scanner placeholder — replace it with `ScannerView()`.

---

## Task Breakdown

1. **Inspect first** — read the files listed above and `App/RootTabView.swift`; note exact API names. Write nothing yet.
2. `Features/Scanner/OverlayGeometry.swift` (pure)
3. `Features/Scanner/OverlayCanvas.swift`
4. `Features/Scanner/ScannerViewModel.swift`
5. `Features/Scanner/ScannerView.swift`
6. Swap the Scanner placeholder in `RootTabView` (one-line change); if no tab uses `PlaceholderTab` anymore, delete it.
7. **Validate** — warning gate + unit tests clean; previews for both a tall and a wide synthetic image
   (draw them with `UIGraphicsImageRenderer`), injecting `.modelContainer(PreviewSampleData.shared)`.
   Visual check (proven in prompt 5): a temporary hosted test puts the screen in a `UIHostingController` inside a
   `UIWindow`, captures it with `drawHierarchy`, writes PNGs to `build/` (import SwiftData); view, then delete both.
   Mark prompt 6 `[x]` in CLAUDE.md and add a Change Log row.

---

## Detailed Requirements

### `OverlayGeometry` — `nonisolated enum`, pure (no SwiftUI import)
- `nonisolated enum LineKind: Hashable, Sendable { case entry, stopLoss, target, calibrationUpper, calibrationLower }`.
- `fittedRect(imageSize: CGSize, in container: CGSize) -> CGRect` — aspect-fit, centred; `.zero` for degenerate sizes.
- `viewY(unitY: Double, in rect: CGRect) -> CGFloat`; `unitY(viewY: CGFloat, in rect: CGRect) -> Double` clamped to 0…1.
- `nearestLine(toViewY: CGFloat, candidates: [(kind: LineKind, unitY: Double)], in rect: CGRect, hitRadius: CGFloat = 22) -> LineKind?`.

### `OverlayCanvas`
- Inputs: `image: UIImage`, `lines: [OverlayLine]` where `nonisolated struct OverlayLine: Identifiable, Sendable`
  has `kind`, `unitY`, `color: Color`, `badge: String`, `isDashed`; callbacks `onDrag(LineKind, Double)` and `onDragEnded()`.
- `GeometryReader` → `Image(uiImage:).resizable().scaledToFit()` plus, in the same frame, a `Canvas` that draws
  every line only across `fittedRect` (1.5 pt; target dashed; calibration lines secondary-grey dashed) and light
  zone fills: entry↔SL `Theme.loss` 8 %, entry↔target `Theme.profit` 8 %.
- Badges are SwiftUI views (capsule, `Theme.surface` fill, 1 pt border in the line colour,
  `.caption.monospacedDigit()`) pinned to the trailing edge inside the fitted rect at each line's viewY, clamped visible.
- One `DragGesture(minimumDistance: 0)`: on start pick `nearestLine` within 22 pt (44 pt band) — ignore drags that
  start in letterbox bars; on change report `unitY(viewY:)`; `.sensoryFeedback(.selection, …)` on grab.
- Accessibility: each line is an element ("Entry, ₹52.35") with `accessibilityAdjustableAction` that nudges by
  one ₹0.05 tick via a callback; the image has a label.
- Rotation and resizing must keep lines on the same prices: recompute everything per layout pass, cache nothing in view points.

### `ScannerViewModel` — `@Observable` (MainActor by default)
- State: `pickerItem`, `decoded: DecodedChart?`, `phase` (`.empty`, `.analyzing`, `.needsCalibration`, `.ready`,
  `.failed(String)`), `scaleFit: PriceScaleFit?`, active `scale: PriceScale?`, calibration unitYs (0.30 / 0.70)
  and price inputs, `detections`, `selectedPattern = .customSetup`, `entryPrice`, `stopLoss`, `targetPrice`,
  `targetLinked = true`, `rrMultiplier` (from `UserRiskProfile`, default 2), `draft: TradeDraft?`.
- `load(_ item:)` — cancel any running task; `loadTransferable(type: Data.self)` → `ImagePreprocessor.decode` →
  `async let` `detectScale` + `detect` → with a scale: entry = snap(price(atUnitY: 0.45)), SL = snap(price(0.60)),
  target linked; without: `.needsCalibration`. Errors → `.failed(message)`.
- `drag(_ kind:, toUnitY:)` — calibration kinds store unitY; trade kinds → `scale.price(atUnitY:)` → `Money.snap` →
  clamp so `stopLoss ≤ entry − 0.05` and `target ≥ entry + 0.05` (D1). Dragging target sets `targetLinked = false`;
  while linked, target = entry + rr × (entry − SL) after every entry/SL change. `relinkTarget()`; `nudge(kind, ticks:)`.
- `applyCalibration(upperPrice:lowerPrice:)` → `PriceScale.twoPoint` → `.ready` + default lines, or a readable error.
- `overlayLines` (computed) builds `OverlayLine`s from prices via `scale.unitY(forPrice:)` with `INRFormat` badges.
- `makeDraft() -> TradeDraft` (symbol "", `selectedPattern.rawValue`, prices, quantity 0 — the sheet sizes it, notes "",
  `decoded?.jpegData`); `reset()` clears everything.

### `ScannerView`
- `NavigationStack`, title "Scanner". Empty state: `ContentUnavailableView` + `PhotosPicker` "Import Chart".
- With an image: `OverlayCanvas` (≈ 60 % of available height); status row (`ProgressView` while analyzing,
  "Price axis detected · N ticks", or "Calibrate manually"); pattern chips — detections first with confidence %,
  then all `PatternTag`s; when the detector has no model show "Auto-detect unavailable — pick a pattern" (D13).
- Levels row: Entry / SL / Target in `Theme.profit` / `Theme.loss` / `Theme.target`, R:R, "Relink 1:2" when unlinked.
  Toolbar: replace image (`PhotosPicker`), "Recalibrate".
- Calibration mode: the two grey lines plus decimal fields "Upper line price" / "Lower line price" and **Apply**,
  with inline validation errors.
- Primary **Plan Trade** (disabled unless `.ready`) → `vm.draft = vm.makeDraft()` →
  `.sheet(item: $vm.draft) { TradeActionSheet(draft: $0, onExecuted: { _ in vm.reset() }) }`.

---

## Output Specification

| Action | File path | Contents |
|--------|-----------|----------|
| CREATE | `CandleStickLens/Features/Scanner/OverlayGeometry.swift` | pure geometry + `LineKind` |
| CREATE | `CandleStickLens/Features/Scanner/OverlayCanvas.swift` | canvas, badges, gestures, `OverlayLine` |
| CREATE | `CandleStickLens/Features/Scanner/ScannerViewModel.swift` | `@Observable` state + logic |
| CREATE | `CandleStickLens/Features/Scanner/ScannerView.swift` | screen |
| MODIFY | `CandleStickLens/App/RootTabView.swift` | Scanner tab → `ScannerView()` |
| MODIFY | `CLAUDE.md` | index status + Change Log row |

Show **only these files** in your output.

---

## Constraints

- Do NOT store view-space coordinates for trade lines; do NOT use container height for mapping.
- Do NOT run Vision on the main actor or fabricate detections; do NOT mutate SwiftData here (the sheet does via `TradeLedger`).
- Do NOT add pinch-zoom, log-scale support, or new dependencies. No shadows, gradients, materials.
- Do NOT modify Core files, other features, or `project.pbxproj`.
- Keep explanations to 2–3 sentences. If an upstream API is missing or differs, stop and report it.

---

## Success Criteria

- [ ] Warning gate prints only `** TEST BUILD SUCCEEDED **`; unit tests pass
- [ ] Hand-check: verified geometry fixtures hold for `OverlayGeometry`
- [ ] Lines stay on their prices across rotation and between tall and wide previews
- [ ] SL < entry < target is enforced while dragging; linked target follows the R:R multiplier
- [ ] OCR failure lands in manual calibration; Plan Trade opens `TradeActionSheet` with the draft

Show only changed/created files.
