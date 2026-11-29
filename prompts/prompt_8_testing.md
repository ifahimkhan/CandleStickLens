# Prompt 8 — Unit Tests (Swift Testing)

> **Before starting**: Read `CLAUDE.md` (Concurrency Rules, Build & Test, Domain Math, Vision Pipeline).
> Do not proceed without it.

---

## Role

You are a senior iOS test engineer (Swift Testing, SwiftData in-memory stores, floating-point money). You are
working inside an existing project. Do not change production behaviour. Make only the changes described below.

---

## Goal

`CandleStickLensTests` deterministically verifies `PositionSizer`, `PnLEngine` cash debit/credit math,
`TradeLedger` flows, `PriceAxisOCR` pixel↔price interpolation (`PriceScale`, `VisionGeometry`,
`PriceLabelParser`), `INRFormat`, `DataSeeder` and `OverlayGeometry` — all green, under 10 s, zero warnings.

---

## Context Snapshot

- Swift Testing (`import Testing`, `@Test`, `#expect`, `#require`, `@Test(arguments:)`). The test target does
  **not** default to MainActor: plain `struct` suites for `nonisolated` pure types; `@MainActor` suites for
  `TradeLedger`, `DataSeeder`, `ModelContainerFactory` (verified rule).
- MemberImportVisibility is on: import `Foundation`, `SwiftData`, `CoreGraphics` explicitly where used, plus
  `@testable import CandleStickLens`.
- SwiftData: a fresh `ModelContainerFactory.make(inMemory: true)` per test (parallel-safe), then
  `DataSeeder.seedIfNeeded(in: container.mainContext)`.
- **Never call Vision in tests** (46 s / 204 s for one image on simulators). Test only the pure functions.
- Requires prompts 3 and 4. `OverlayGeometryTests` only if prompt 6 is done — otherwise skip that file.
- Money comparisons: `Money.isApproximatelyEqual` / tolerance 0.005; unit-space comparisons tolerance 1e-9.

---

## Task Breakdown

1. **Inspect first** — read every type under test and note the real API names. If a fixture below disagrees with
   the code, re-derive from CLAUDE.md → Domain Math and **report** the discrepancy; never edit production code
   or loosen a tolerance to make a test pass.
2. Delete the template `CandleStickLensTests/CandleStickLensTests.swift` (`git rm`).
3. Create the test files below, one suite per type, descriptive `@Test("…")` names.
4. **Validate** — run the CLAUDE.md unit-test command (expect `** TEST SUCCEEDED **`, no `failed` lines) and the
   warning gate. Mark prompt 8 `[x]` in CLAUDE.md and add a Change Log row.

---

## Test Matrix (expected values verified 2026-11-29)

### `PositionSizerTests` (nonisolated)
- Standard: equity 1,00,000, risk 1 %, entry 52.35, SL 51.15, cash 1,00,000 → riskAmount 1000, riskPerShare 1.20,
  quantity 833, capitalRequired 43,607.55, target1to2 54.75, target1to3 55.95, `isCashConstrained == false`.
- Float trap: entry 110.20, SL 110.00, risk ₹1,000 → quantity **5000** (raw-double floor gives 4999).
- Cash-constrained: same as standard but cash 20,000 → affordableQuantity 382, `isCashConstrained == true`.
- `init?` returns nil (parameterized): SL == entry, SL > entry, risk % 0, entry 0, NaN entry, negative equity.
- `Money.snap` (₹0.05 tick): 52.37 → 52.35, 52.38 → 52.40, 3,121.12 → 3,121.10, 3,121.13 → 3,121.15 (computed; avoid exact half-ticks).

### `PnLEngineTests` (nonisolated, using `TradeFigures` memberwise init)
- `cashAfterOpening(1,00,000, 833, 52.35)` = 56,392.45; `cashAfterClosing(56,392.45, 833, 54.75)` = 1,01,999.20.
- Realized 1,999.20 and ≈ 4.5845 %; unrealized at LTP 53.00 = 541.45 and ≈ 1.2416 %;
  summary equity 1,00,541.45 with cash 56,392.45 and one open trade.
- Invariant on a mixed portfolio (2 open, 2 closed): `realized + unrealized == equity − initialCapital`.
- `closingStatus`: exit > entry → `.closedWin`; exit == entry → `.closedLoss` (D5); exit < entry → `.closedLoss`.
- `winRates`: "Bullish Hammer" 2 wins + 1 loss → 2/3; open trades ignored; a pattern with only open trades is absent;
  sorted by closed count desc.

### `TradeLedgerTests` (`@MainActor`)
- `open` (833 @ 52.35): cash 56,392.45; one trade, status `.open`, `currentPrice == 52.35`, one snapshot.
- `open` throws and leaves wallet + trade count unchanged for: `insufficientCash`, `invalidLevels` (SL ≥ entry,
  target ≤ entry), `invalidSymbol` ("SUZ LON"), `invalidQuantity` (0). Symbol "suzlon" is stored as "SUZLON".
- `recordPrice`: 51.00 → `.stopLossHit`; 55.00 → `.targetHit`; 53.00 → `nil`; snapshot count grows each time;
  on a closed trade → `tradeNotOpen`.
- `close` @ 54.75 → cash 1,01,999.20, `.closedWin`, `exitPrice`/`exitDate` set; separate test: close @ 52.35 →
  cash exactly 1,00,000.00 and `.closedLoss`.
- `topUp(50,000)` → initial 1,50,000 and cash +50,000; `topUp(0)` → `invalidAmount`.
- `reset(capital: 2,00,000)` → zero `PaperTrade`, zero `PriceSnapshot` (cascade), initial == cash == 2,00,000.

### `PriceAxisOCRTests` (nonisolated, pure only)
- `twoPoint((0.2, 120), (0.8, 60))` → `price(atUnitY: 0.5) == 90`, `unitY(forPrice: 100) ≈ 0.4`; round trip
  price → unitY → price for 5 prices.
- `twoPoint` returns nil for |Δy| < 0.05 and when the upper point's price ≤ the lower point's price.
- `fit`: ticks 1240/1230/1220/1210/1200 at 0.10/0.25/0.40/0.55/0.70 + last-price label 1226.35 at 0.30475 + outliers
  (1226.35 at 0.02, 70 at 0.85, 30 at 0.95) → `inlierCount == 6`, `price(atUnitY: 0.40)` = 1220 ± 0.01, slope < 0.
- `fit` trim pass: the five ticks + a near-miss tick 1215 at unitY 0.480 (0.005 off the line) → succeeds with
  `inlierCount == 5` and `price(atUnitY: 0.40)` = 1220 ± 0.01 (computed; without the trim pass it would be rejected).
- `fit` returns nil for: 2 ticks only; prices increasing downward; ticks spanning < 0.25.
- `VisionGeometry.unitY`: box midY 0.75, cropRect (1640, 0, 360, 2000), imageHeight 2000 → 0.25;
  cropRect (1640, 400, 360, 1200), imageHeight 2000 → 0.35.
- `PriceLabelParser` (parameterized): "1,234.50" → 1234.5, "₹52.35" → 52.35, "1,25,000" → 125000, " 980 " → 980;
  nil for "10:15", "1.2K", "+1.25%", "-3.40", "Nov", "".
- `VisionPatternDetector(modelURL: nil).detect` → `[]`; default init `isModelAvailable == false` (no model bundled, D13).

### `INRFormatTests` (nonisolated)
- `currency(125000)` "₹1,25,000.00"; `currency(12345678.9)` "₹1,23,45,678.90"; `signedCurrency(1250.5)` "+₹1,250.50";
  `signedCurrency(-500)` "-₹500.00"; `signedCurrency(0)` "₹0.00"; `signedPercent(4.5845272206303695)` "+4.58%";
  `signedPercent(-1.5)` "-1.50%"; `signedPercent(0)` "0.00%"; `quantity(125000)` "1,25,000".

### `DataSeederTests` (`@MainActor`)
- Seeding twice → exactly one wallet (1,00,000 / 1,00,000) and one profile (1.0, 2.0).

### `PreviewSampleDataTests` (`@MainActor`)
- `PreviewSampleData.shared` holds 5 trades (2 open), 15 snapshots, wallet cash 8,972.45 ± 0.005;
  `sampleOpenTrade.symbol == "SUZLON"`. (Nothing else executes this fixture before prompt 5's previews.)

### `OverlayGeometryTests` (nonisolated — only if prompt 6 is done)
- `fittedRect(1179×2556 in 390×600)` = (56.62, 0, 276.76, 600) ± 0.01; `fittedRect(1920×1080 in 390×600)` =
  (0, 190.3125, 390, 219.375); wide unitY 0.5 → viewY 300; tall unitY 0.25 → viewY 150; `unitY(viewY:)` clamps to 0…1;
  `nearestLine` picks the closest line within 22 pt and returns nil outside it.
- Same file, `@MainActor` suite on `ScannerPreviewChart.model(size: ScannerPreviewChart.wideSize)`: defaults 1216.65 / 1206.65 / 1236.65; SL drag to unitY 0.30 → 1216.60 (target 1216.75); target drag to 0.10 → 1240.00 unlinked, entry to 0.05 → 1239.95, relink → 1306.55.

---

## Output Specification

| Action | File path | Contents |
|--------|-----------|----------|
| DELETE | `CandleStickLensTests/CandleStickLensTests.swift` | template example |
| CREATE | `CandleStickLensTests/PositionSizerTests.swift` | sizing |
| CREATE | `CandleStickLensTests/PnLEngineTests.swift` | cash + P&L math |
| CREATE | `CandleStickLensTests/TradeLedgerTests.swift` | ledger flows (in-memory SwiftData) |
| CREATE | `CandleStickLensTests/PriceAxisOCRTests.swift` | scale, geometry, parser |
| CREATE | `CandleStickLensTests/INRFormatTests.swift` | ₹ formatting |
| CREATE | `CandleStickLensTests/DataSeederTests.swift` | seeding idempotency |
| CREATE | `CandleStickLensTests/PreviewSampleDataTests.swift` | preview fixture sanity |
| CREATE | `CandleStickLensTests/OverlayGeometryTests.swift` | only if prompt 6 is done |
| MODIFY | `CLAUDE.md` | index status + Change Log row |

Show **only these files** in your output.

---

## Constraints

- Do NOT modify production code; report bugs you find instead. Do NOT touch `CandleStickLensUITests/`.
- Do NOT use Vision, the network, real disk stores, `Thread.sleep`, or random data without a fixed seed.
- Do NOT mix XCTest into these files; Swift Testing only.
- Keep explanations to 2–3 sentences.

---

## Success Criteria

- [ ] Unit-test command prints `** TEST SUCCEEDED **` with no `failed` lines; total runtime < 10 s
- [ ] Warning gate prints only `** TEST BUILD SUCCEEDED **`
- [ ] Every fixture in the matrix is asserted with the stated tolerance
- [ ] Any production discrepancy is reported, not patched over

Show only changed/created files.
