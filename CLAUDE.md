# CLAUDE.md — CandleStickLens

> Persistent memory for Claude Code. Read fully before any task.
> ✅ = verified on 2026-11-29 by a scratch build + test run (Xcode 26.5, Swift 6.3.2, iOS 26.5 + 18.5 simulators),
> by iOS SDK header inspection, or by a macOS Foundation script — the source is noted where it isn't the build.

## App Identity

- **Name**: CandleStickLens. The spec spells it "CandlestickLens"; the on-disk folders, target and module are
  `CandleStickLens` — always use that exact casing in paths (`@testable import CandleStickLens`).
- **Purpose**: Offline iOS app for Indian equity traders (NSE/BSE) to scan chart screenshots, size positions
  by risk, and track manual paper trades locally.
- **Users**: Retail swing/positional traders working from Kite (mobile) and TradingView (desktop) screenshots.
- **Platform**: iOS 17.0+, iPhone + iPad, SwiftUI. Single user, on-device. No accounts, no network, no secrets.
- **Status**: Greenfield — Xcode 26.5 template ("Initial Commit"). Prompts in `prompts/` build it.

## Decisions (override here — prompts follow this table)

| # | Topic | Default | Why |
|---|-------|---------|-----|
| D1 | Direction | Long-only: `stopLoss < entry < target` | All pattern tags are bullish; delivery shorts don't exist |
| D2 | Charges | None (no brokerage/STT/GST/stamp duty) | Not in spec |
| D3 | Risk base | `riskAmount = currentEquity × risk% / 100` | Standard account-% sizing |
| D4 | Cash shortfall | Pre-fill `affordableQuantity` + warning; ledger rejects `capitalRequired > availableCash` | Cash never negative |
| D5 | Breakeven | `exit > entry` → `.closedWin`, otherwise `.closedLoss` | Spec enum has 3 cases |
| D6 | Status storage | Persist `statusRaw: String`; computed `status: TradeStatus` | Enum `#Predicate` is unreliable; raw-string predicate ✅ |
| D7 | Deployment target | iOS 17.0 (template shipped 26.5) | Spec says 17+; paired iPhone runs iOS 18.1.1 and refuses a 26.5 build ✅ |
| D8 | Language mode | Swift 6 (`SWIFT_VERSION = 6.0`, all 3 targets) | Spec: warning-free Swift 6 ✅ |
| D9 | Liquid Glass | Accept system glass on tab/nav bars (iOS 26+); all app-drawn UI is Flat 2.0 | Apple's opt-out is temporary; key name unverified locally — check Apple docs before using |
| D10 | App Group | Constant `group.com.ifahimkhan.candlesticklens` shown in Settings; **no entitlement yet**; store uses `groupContainer: .none` | Entitlement needs team provisioning; `.none` stops a future entitlement from silently relocating the store |
| D11 | Target colour | Blue `#3B82F6` (same palette family as `#10B981` / `#EF4444`) | Spec gives no hex |
| D12 | Price snapping | Overlay prices snap to ₹0.05 | Simple tick; no exchange validation for paper trades |
| D13 | Pattern detection | Stub returns `[]` unless a CoreML model is bundled; user always picks the tag | Never fabricate detections |
| D14 | Deleting trades | Not in v1 (only Settings → Reset wipes everything) | Keeps realized P&L consistent with cash |
| D15 | Number display | Always `en_IN`, ₹, 2 decimals, regardless of device locale | Spec |

## Tech Stack

- Xcode 26.5 (17F42), Swift 6.3.2, iOS SDK 26.5, deployment target iOS 17.0.
- UI: SwiftUI. UIKit only for `UIImage` / `UIGraphicsImageRenderer` image utilities.
- State: Observation `@Observable` view models (no `ObservableObject`, no Combine).
- Persistence: SwiftData (`@Model`, `@Query`, `ModelContainer`). No Core Data; no UserDefaults for app state.
- Vision: `VNRecognizeTextRequest` (iOS 13+, not deprecated ✅; never pin Revision1/2 — deprecated in iOS 18).
  CoreML hook only (no model shipped).
- Photos: `PhotosPicker` (out-of-process; no photo-library usage string needed).
- Tests: Swift Testing (`import Testing`, `@Test`, `#expect`) in `CandleStickLensTests`. UI-test target = template.
- Dependencies: none (no SPM). Network: none. Auth: none. Env vars/secrets: none.

## Build Settings That Shape the Code

- App target: `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, `SWIFT_APPROACHABLE_CONCURRENCY = YES`.
  Test targets do **not** default to MainActor.
- `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES` → every file imports each module whose members it uses
  (`import UIKit` for `UIImage`/`UIColor`, `import CoreGraphics` for `CGRect` math, `import SwiftData` in tests…).
  Files using `.modelContainer` / `@Query` import both SwiftData and SwiftUI (`_SwiftData_SwiftUI` overlay) ✅.
- All three folders are `PBXFileSystemSynchronizedRootGroup`s: files under `CandleStickLens/` are compiled and
  bundled automatically. **Never add file references to `project.pbxproj`.** Never put non-source files
  (markdown, scripts, fixtures) under `CandleStickLens/` — they would ship inside the app.
- `GENERATE_INFOPLIST_FILE = YES` (no Info.plist file). Bundle id `com.fahim.sharingun.CandleStickLens`, team `U6FPT8HM47`.
- Scheme `CandleStickLens` (auto-created). Simulators installed: iOS 18.5, 26.3, 26.5 (no iOS 17 runtime).

## Build & Test (run from repo root)

```sh
# Warning gate — clean build so every warning re-emits. Expected output: only "** TEST BUILD SUCCEEDED **"
xcodebuild -project CandleStickLens.xcodeproj -scheme CandleStickLens \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.5' clean build-for-testing 2>&1 \
  | grep -E '\.swift:[0-9]+:[0-9]+: (warning|error)|\*\* TEST BUILD' | sort -u

# Unit tests (Swift Testing). Expected: "** TEST SUCCEEDED **" and no "failed" lines
xcodebuild -project CandleStickLens.xcodeproj -scheme CandleStickLens \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.5' \
  -only-testing:CandleStickLensTests test 2>&1 | grep -E 'failed|error:|\*\* TEST' | sort -u
```

- Keep the `.swift:line:col:` filter: Xcode 26 prints `appintentsmetadataprocessor … warning: Metadata extraction
  skipped` on every build — tool noise, not a code warning ✅.
- Back-deploy check before release: add `-destination 'platform=iOS Simulator,name=iPhone 16,OS=18.5'`.
- Never run Vision OCR in unit tests: one tiny image took 46 s (iOS 26.5 sim) and 204 s (iOS 18.5 sim) ✅.
- `xcodebuild test` runs on throwaway simulator clones (parallel testing) that are deleted afterwards. To inspect the
  real store, pass `-parallel-testing-enabled NO`; it lives at `<app data container>/Library/Application Support/default.store` ✅.

## Concurrency Rules

- Types in the app target are implicitly `@MainActor`. A nonisolated test calling them fails with
  "call to main actor-isolated … in a synchronous nonisolated context" ✅.
- Mark pure value types `nonisolated`: math engines, `PriceScale`, formatters, DTOs, enums, `Error` types.
  They are then callable from plain test suites and background code ✅.
- `@Model` classes are readable from nonisolated code ✅, but app code touches SwiftData only on the main actor
  (`mainContext` / `@Environment(\.modelContext)`). No `ModelActor` in v1.
- With approachable concurrency a plain `nonisolated async` func runs on the *caller's* actor (SE-0461). Heavy work
  (Vision, image decode/resize) goes in `@concurrent` funcs — verified off-main, compiles at iOS 17.0 ✅.
- Only Sendable values cross into `@concurrent` work: `CGImage` (`@unchecked Sendable` ✅), `UIImage`
  (`NS_SWIFT_SENDABLE` ✅), `Data`, value structs. Convert Vision observations to plain structs before returning.
  Never pass `@Model` objects across actors.
- Test suites that call MainActor helpers (`TradeLedger`, `DataSeeder`, `ModelContainerFactory`) are `@MainActor` ✅.

## Project Structure (target state)

```
CandleStickLens/                      ← repo root
├── CLAUDE.md · prompts/ · .gitignore
├── CandleStickLens.xcodeproj
├── CandleStickLens/                  ← app target (synchronized folder)
│   ├── App/            CandleStickLensApp · RootTabView
│   ├── Core/
│   │   ├── Design/     Theme · FlatComponents
│   │   ├── Formatting/ INRFormat
│   │   ├── Storage/    VirtualWallet · UserRiskProfile · PaperTrade (+TradeStatus) · PriceSnapshot
│   │   │               ModelContainerFactory · DataSeeder · AppGroup · PreviewSampleData
│   │   ├── Math/       Money · PositionSizer · PnLEngine
│   │   ├── Trading/    TradeDraft · TradeLedger
│   │   └── Vision/     ImagePreprocessor · PriceScale · PriceAxisOCR · PatternDetector
│   ├── Features/
│   │   ├── Scanner/    ScannerView · ScannerViewModel · OverlayCanvas · OverlayGeometry
│   │   ├── PaperTrade/ TradeActionSheet · PortfolioDashboardView · UpdatePriceSheet · TradeRowView
│   │   └── Settings/   SettingsView
│   └── Assets.xcassets
├── CandleStickLensTests/             ← Swift Testing unit tests
└── CandleStickLensUITests/           ← template, untouched
```

## Domain Ownership Map

| Domain | Directory / files | Prompt |
|--------|-------------------|--------|
| Architecture + design system | build settings, `App/`, `Core/Design/`, `Core/Formatting/`, `.gitignore` | 1 |
| Storage | `Core/Storage/*`, container + seeding wiring in `App/CandleStickLensApp.swift` | 2 |
| Domain logic | `Core/Math/*`, `Core/Trading/*` | 3 |
| Vision | `Core/Vision/*` | 4 |
| Paper-trade UI | `Features/PaperTrade/*` | 5 |
| Scanner UI | `Features/Scanner/*` | 6 |
| Settings UI | `Features/Settings/*` | 7 |
| Tests | `CandleStickLensTests/*` | 8 |

## Architecture Rules

- Layers: SwiftUI views → `@Observable` view model (only where a screen has real state: Scanner) →
  Core services (`TradeLedger`, `PriceAxisOCR`, `PatternDetector`) → SwiftData models / pure engines.
- **`TradeLedger` is the only code that mutates `VirtualWallet`** (cash, capital) or a trade's lifecycle
  (status, exit, price history). Views never do cash math.
- `PositionSizer` and `PnLEngine` are pure, `nonisolated`, deterministic — no SwiftData or UI imports.
  `PnLEngine` takes `TradeFigures` value snapshots built from `PaperTrade`.
- Money is `Double` (spec). Round every stored wallet mutation to paise (`Money.roundToPaise`).
  Tests compare money with tolerance 0.005.
- Exactly one `VirtualWallet` and one `UserRiskProfile`, created by `DataSeeder.seedIfNeeded` (idempotent).
- Navigation: `RootTabView` = `TabView` with `.tabItem` + `.tag` (iOS 18's `Tab` API is unavailable at 17.0).
  Each tab's root view (`ScannerView`, `PortfolioDashboardView`, `SettingsView`) owns its `NavigationStack`;
  `RootTabView` hosts them directly — never wrap them in a second stack. Sheets use `.sheet(item:)` with Identifiable values.
- Scanner → trade hand-off is the `TradeDraft` value. Its `patternType` is a `String` (`PatternTag.rawValue`)
  so `Core/Trading` never imports `Core/Vision` types.
- APIs newer than iOS 17 only behind `if #available`; prefer iOS 17 equivalents.
- Every async action shows progress and a readable error (`LocalizedError`). Never swallow errors.
- Number fields are text-backed via `DecimalInput`; never `TextField(value:format:)` with `.decimalPad` (stale values).
- Previews use one long-lived in-memory container, `PreviewSampleData.shared`, compiled in all configurations
  (no `#if DEBUG` — `#Preview` blocks compile in Release too). Every SwiftData-backed `#Preview` injects
  `.modelContainer(PreviewSampleData.shared)`; never read preview models from a temporary container.

## Coordinate Spaces (Scanner + Vision)

- Canonical space = **unit image space**: `unitY ∈ [0, 1]`, 0 = top edge of the orientation-normalised image,
  1 = bottom. Ticks, calibration points and line positions live here, independent of resolution and aspect ratio.
- Vision → unit: boxes are normalised to the cropped image with a bottom-left origin:
  `pixelY = cropRect.minY + (1 − box.midY) × cropRect.height`; `unitY = pixelY / imageHeight`
  (`cropRect` in top-left pixel coordinates, as `CGImage.cropping(to:)` uses).
- Unit → view: compute the aspect-fit rect of the image inside the canvas (`OverlayGeometry.fittedRect`), then
  `viewY = rect.minY + unitY × rect.height`. Never use the container height — letterbox bars differ between tall
  Kite (≈ 9:19.5) and wide TradingView (16:9) screenshots.
- Price ↔ unit: `PriceScale` (`price = slope × unitY + intercept`, `slope < 0`). Trade lines store **prices only**;
  their unitY is derived on every layout pass.
- Normalise EXIF orientation (redraw to `.up`) before OCR or display so pixel rows match what the user sees.

## SwiftData Schema (summary — source of truth is `Core/Storage/`)

| Model | Fields | Notes |
|-------|--------|-------|
| `VirtualWallet` | `initialCapital`, `availableCash` | Seed ₹1,00,000 / ₹1,00,000; `initialCapital` includes top-ups |
| `UserRiskProfile` | `riskPercentPerTrade` (1.0 = 1%), `defaultRRMultiplier` | Seed 1.0 / 2.0 |
| `PaperTrade` | `id` (unique UUID), `symbol`, `patternType`, `entryPrice`, `stopLoss`, `targetPrice`, `currentPrice`, `quantity`, `statusRaw` (+ computed `status`), `entryDate`, `exitDate?`, `exitPrice?`, `notes`, `chartImageData?` (`.externalStorage`), `priceHistory` (cascade) | Logic-free |
| `PriceSnapshot` | `timestamp`, `price`, `trade?` (inverse) | Relationship arrays are unordered — sort by timestamp |

- `TradeStatus`: `open`, `closedWin`, `closedLoss` (String raw values, `nonisolated`, Codable, Sendable).
- Predicates compare `statusRaw` with a captured local (`let open = TradeStatus.open.rawValue`) ✅.
- Store: `ModelConfiguration(schema:isStoredInMemoryOnly:groupContainer: .none)` ✅. Tests/previews: in-memory.
- Chart images: downscale to ≤ 2048 px long edge, JPEG quality 0.8, before saving.

## Domain Math (long-only, all ₹)

- `riskAmount = paise(equity × risk% / 100)`; `riskPerShare = paise(entry − SL)`, must be > 0.
- `quantity = floor(riskAmount / riskPerShare + 1e-9)`. Paise rounding is mandatory:
  `floor(1000 / (110.2 − 110.0))` = 4999 on raw doubles, 5000 after rounding ✅.
- `affordableQuantity = min(quantity, floor(availableCash / entry))`; `capitalRequired = paise(qty × entry)`.
- `target(rr) = entry + rr × riskPerShare`; `target1to2` uses rr 2, `target1to3` rr 3; default rr from profile.
- Open: `cash −= paise(qty × entry)`. Close: `cash += paise(qty × exit)`.
- Unrealized = `(LTP − entry) × qty` (open). Realized = `(exit − entry) × qty` (closed).
  Per-trade % = `(price − entry) / entry × 100`.
- `equity = cash + Σ open(qty × currentPrice)`. Invariant: `realized + unrealized = equity − initialCapital`.
- Portfolio realized % = realized / initialCapital × 100; unrealized % = unrealized / Σ open cost basis × 100.
- Win rate per `patternType` = wins / closed trades of that pattern (open trades excluded; 0-closed patterns hidden).
- Alerts on LTP update: `LTP ≤ SL` → stop-loss hit; `LTP ≥ target` → target hit (in-app alert only).

## Vision Pipeline

- `PriceAxisOCR`: crop the rightmost 18% (full height) of the normalised `CGImage` → `VNRecognizeTextRequest`
  (`.accurate`, `usesLanguageCorrection = false`) → `PriceLabelParser` → `AxisTick(unitY, price)` → `PriceScale.fit`.
- Parser: strip `₹`, commas, spaces; accept `^\d{1,7}(\.\d{1,2})?$`; reject anything containing `:`, `%`,
  letters (K/M/L/Cr) or a sign.
- Fit = robust consensus: candidate pairs with |ΔunitY| ≥ 0.05 → inliers within 0.006 unitY → least-squares refit
  → drop inliers whose residual > 0.004 → refit once more. Accept only if ≥ 3 inliers, slope < 0, inlier span
  ≥ 0.25; otherwise `nil` → manual two-point calibration. (Without the trim pass a single label 0.005 off the
  line leaves residual 0.00408 after refit and would reject an otherwise good 6-tick fit — computed.)
- Outliers to expect: header LTP / %-change text, RSI and volume pane scales. Axis "last price" labels sit on
  the line and are inliers ✅ (fixture verified).
- Log-scale charts fail the fit → manual calibration (v1 limitation).
- LTP from a screenshot (UpdatePriceSheet): OCR the whole image → parsed candidates ranked by closeness to the
  current price → the user taps one. Never auto-apply OCR output.

## Design System — Flat 2.0

- Colours: profit/long/entry `#10B981`, loss/stop-loss `#EF4444`, target `#3B82F6`,
  border `Color.primary.opacity(0.12)`; surfaces from system grouped backgrounds (dark mode automatic).
- Surfaces: flat fill + 1 pt border, corner radius 12 (`.continuous`). **No shadows, gradients, blur or
  materials** in app-drawn UI.
- Type: SF Pro system text styles (Dynamic Type). Every ₹ / qty / % value uses `.monospacedDigit()`.
- Spacing 4 / 8 / 12 / 16 / 24; touch targets ≥ 44 pt.
- All money text goes through `INRFormat`: `₹1,25,000.00` (✅ on iOS sims), `₹1,23,45,678.90`, signed `+₹1,250.50` /
  `-₹500.00` (ASCII hyphen), zero `₹0.00`, percent `+4.58%` / `-1.50%` / `0.00%`, quantity `1,25,000`
  (✅ via macOS Foundation, same ICU data — prompt 8 confirms them on iOS).
- P&L tint: > 0 profit green, < 0 loss red, 0 secondary.

## Naming Conventions

| Kind | Convention | Example |
|------|-----------|---------|
| Screens / sheets | `<Name>View`, `<Name>Sheet` | `PortfolioDashboardView`, `UpdatePriceSheet` |
| View models | `<Feature>ViewModel` (`@Observable`) | `ScannerViewModel` |
| SwiftData models | singular noun | `PaperTrade` |
| Pure engines | noun, `nonisolated struct/enum` | `PositionSizer`, `PriceScale` |
| Tests | `<Type>Tests.swift`, one suite per type | `PositionSizerTests` |

- One primary type per file; file named after it.

## Critical Rules for Claude Code

### Always
- Read this file and every file you will touch before editing; follow the prompt's output table exactly.
- Run the warning gate after each prompt: zero Swift warnings and errors.
- Use the exact casing `CandleStickLens` in every path.
- Show only changed/created files; keep explanations to 2–3 sentences.
- When a prompt is done, mark it `[x]` in the index below and add one Change Log row.

### Never
- Edit `project.pbxproj` beyond the build settings a prompt names.
- Add SPM packages, network calls, analytics, or market-data APIs.
- Mutate wallet cash outside `TradeLedger`, or do money math in views.
- Use enums in `#Predicate`, or pass `@Model` objects across actors.
- Run Vision in unit tests, or fabricate pattern detections / OCR results.
- Use shadows, gradients or materials in app-drawn UI.
- Commit or push unless the user asks.

## Prompt File Index

Run each prompt in a fresh session: "Read `prompts/prompt_N_….md` and execute it."

| # | File | Domain | Priority | Status | Depends on |
|---|------|--------|----------|--------|-----------|
| 1 | `prompts/prompt_1_architecture.md` | Build settings, skeleton, design system, ₹ formatting | P1 | [x] done | — |
| 2 | `prompts/prompt_2_storage.md` | SwiftData models, container, seeding | P1 | [x] done | 1 |
| 3 | `prompts/prompt_3_domain_logic.md` | PositionSizer, PnLEngine, TradeLedger | P1 | [x] done | 2 |
| 4 | `prompts/prompt_4_vision.md` | Price-axis OCR, calibration, pattern stub | P1 | [x] done | 1 |
| 5 | `prompts/prompt_5_ui_paper_trade.md` | Trade sheet, portfolio, update price | P1 | [x] done | 3, 4 |
| 6 | `prompts/prompt_6_ui_scanner.md` | Scanner + OverlayCanvas | P1 | [x] done | 4, 5 |
| 7 | `prompts/prompt_7_ui_settings.md` | Settings | P2 | [x] done | 3 |
| 8 | `prompts/prompt_8_testing.md` | Unit tests | P1 | [x] done | 3, 4 (6 for geometry tests) |

Parallel/early options: 4 can run right after 1 (alongside 2–3); 7 needs only 3; 8 can run right after 4
(skip its geometry file) to lock the math before any UI exists.

## Out of Scope (v1) / Future

- Share Extension: needs the App Group entitlement **and** a deliberate store migration from the app sandbox
  to the group container (not a flag flip — see D10).
- Shorts, charges/taxes, multiple wallets, CloudKit, live prices, notifications, log-scale OCR, chart zoom,
  trade edit/delete.
- Introduce a `VersionedSchema` + migration plan before the first schema change after release.

## Change Log

| Date | Change | Prompt |
|------|--------|--------|
| 2026-11-29 | Prompt set generated; decisions D1–D15 recorded; toolchain facts verified by scratch build | — |
| 2026-11-29 | iOS 17.0 + Swift 6 settings; app entry in `App/`; `RootTabView` (3 placeholder tabs); `Theme`, `FlatComponents`, `INRFormat`; `.gitignore`. Prompt-set fix: tab root views own their `NavigationStack` | prompt_1 |
| 2026-11-29 | SwiftData models (`VirtualWallet`, `UserRiskProfile`, `PaperTrade` + `TradeStatus`, `PriceSnapshot`), `ModelContainerFactory` (`groupContainer: .none`), `DataSeeder`, `AppGroup`, `PreviewSampleData.shared`; app wires container + seeding. Two launches leave 1 wallet (₹1,00,000) + 1 profile (1.0, 2.0) in the real store | prompt_2 |
| 2026-11-29 | `Money`, `PositionSizer`, `PnLEngine` (+ `TradeFigures`, `PortfolioSummary`, `PatternWinRate`), `TradeDraft`, `TradeLedger` (+ `LedgerError`, `PriceAlert`, save-or-rollback). All reference fixtures matched exactly in a temporary test (deleted) | prompt_3 |
| 2026-11-29 | `ImagePreprocessor` (ImageIO decode; `@MainActor` UIImage helpers), `PriceScale` (+ fit, parser, `VisionGeometry`), `PriceAxisOCR`, `PatternDetector` stub. Temporary checks (deleted) passed incl. real OCR on a synthetic 1179×2556 screenshot (26.8 s) | prompt_4 |
| 2026-11-29 | `PortfolioDashboardView`, `TradeActionSheet`, `UpdatePriceSheet`, `TradeRowView`, `DecimalInput` (text-backed number fields); Portfolio tab live. Rendered light/dark in a temporary check (deleted): all figures match | prompt_5 |
| 2026-11-29 | `OverlayGeometry`, `OverlayCanvas`, `ScannerViewModel`, `ScannerView` (+ `ScannerPreviewChart`); Scanner tab live. Temporary checks (deleted): view-model clamps/linking exact; tall, wide, landscape and calibration renders put lines on the right prices | prompt_6 |
| 2026-11-29 | `SettingsView` (risk steppers saved immediately, top-up/reset via `TradeLedger`, App Group status, about); `PlaceholderTab` removed — all tabs live. Renders (deleted): settings figures match; 2% risk resizes the trade sheet | prompt_7 |
| 2026-11-29 | 8 Swift Testing files, 63 tests (sizer, P&L, ledger, price-axis math, `INRFormat`, seeder, preview data, overlay geometry + Scanner lines), green on iOS 26.5 and 18.5. `patternStub` is slow on 26.5 (Core Image setup) | prompt_8 |
