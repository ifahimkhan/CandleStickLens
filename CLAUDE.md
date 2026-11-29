# CLAUDE.md — CandleStickLens

> Persistent memory for Claude Code. Read fully before any task.
> ✅ = verified on 2026-11-29 by a scratch build + test run (Xcode 26.5, Swift 6.3.2, iOS 26.5 + 18.5 simulators),
> by iOS SDK header inspection, or by a macOS Foundation script — the source is noted where it isn't the build.

## App Identity

- **Name**: CandleStickLens. The spec spells it "CandlestickLens"; the on-disk folders, target and module are
  `CandleStickLens` — always use that exact casing in paths (`@testable import CandleStickLens`).
- **Purpose**: iOS app for Indian equity traders (NSE/BSE) to scan chart screenshots, size positions, follow daily
  prices synced from the owner's GitHub scanner repo, import screener CSVs, and track paper trades locally.
- **Users**: Retail swing/positional traders working from Kite (mobile) and TradingView (desktop) screenshots.
- **Platform**: iOS 17.0+, iPhone + iPad, SwiftUI. Single user, on-device. No accounts or secrets; the only network
  use is the daily price sync (D16).
- **Status**: Prompts 1–8 merged (PRs #1–#8); feature 9 — market data, Market tab, screener import — built directly.

## Decisions (override here — prompts follow this table)

| # | Topic | Default | Why |
|---|-------|---------|-----|
| D1 | Direction | Long-only: `stopLoss < entry < target` **when those levels are set** (D17) | All pattern tags are bullish; delivery shorts don't exist |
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
| D16 | Market data | Sync daily bars + names from the public repo `github.com/ifahimkhan/stock-entry` (raw.githubusercontent.com): automatically at most once a day, plus **Sync now**; cached on device, works offline between syncs | Owner's daily scanner repo (replaces "no network") |
| D17 | Stop-loss / target | Optional on every trade; screener buys have none; alerts only when a level exists | Owner: "this is paper trade, don't put target / stop-loss" |
| D18 | Sizing without SL | Fixed ₹ amount per stock: `UserRiskProfile.amountPerTrade` (nil → ₹10,000); `qty = floor(amount ÷ price)`, capped by cash | Risk sizing needs an SL |
| D19 | Screener import | CSV via file importer → pick list (already-held stocks unselected) → **Buy selected** at the latest synced close; pattern from the file name | Owner's channel-scan CSVs |

## Tech Stack

- Xcode 26.5 (17F42), Swift 6.3.2, iOS SDK 26.5, deployment target iOS 17.0.
- UI: SwiftUI + Swift Charts (daily candles). UIKit only for `UIImage` / `UIGraphicsImageRenderer` image utilities.
- State: Observation `@Observable` view models (no `ObservableObject`, no Combine). No SPM, auth or secrets.
- Persistence: SwiftData (`@Model`, `@Query`, `ModelContainer`). No Core Data; no UserDefaults for app state.
- Vision: `VNRecognizeTextRequest` (iOS 13+, not deprecated ✅; never pin Revision1/2 — deprecated in iOS 18).
  CoreML hook only (no model shipped).
- Photos: `PhotosPicker` (out-of-process; no photo-library usage string needed). CSVs: SwiftUI `.fileImporter`.
- Network: `URLSession` HTTPS GETs for D16 only. Tests: Swift Testing in `CandleStickLensTests`; UI tests = template.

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

- Keep the `.swift:line:col:` filter: Xcode 26 prints an `appintentsmetadataprocessor … warning` on every build ✅.
- Back-deploy check before release: add `-destination 'platform=iOS Simulator,name=iPhone 16,OS=18.5'`.
- Never run Vision OCR or the network in unit tests (OCR: 26–204 s per tiny image ✅). The app hosting the tests
  gets `MarketStore(service: nil)` (`XCTestConfigurationFilePath` is set ✅), so hosted runs never sync.
- `xcodebuild test` runs on throwaway simulator clones (parallel testing) that are deleted afterwards. To inspect the
  real store, pass `-parallel-testing-enabled NO`; it lives at `<app data container>/Library/Application Support/default.store` ✅.
- `print` from tests on clones only reaches the result bundle: `xcrun xcresulttool get log --type action --path …` ✅.

## Concurrency Rules

- Types in the app target are implicitly `@MainActor`; a nonisolated test calling them fails to compile ✅.
- Mark pure value types `nonisolated`: math engines, `PriceScale`, parsers, formatters, DTOs, enums, `Error` types.
  They are then callable from plain test suites and background code ✅.
- `@Model` classes are readable from nonisolated code ✅ — their computed properties are nonisolated too, so constants
  they read must be `nonisolated static let` (`DataSeeder.defaultAmountPerTrade`) ✅. App code touches SwiftData only
  on the main actor (`mainContext` / `@Environment(\.modelContext)`). No `ModelActor` in v1.
- A plain `nonisolated async` func runs on the *caller's* actor (SE-0461). Heavy work (Vision, image decode, CSV
  parsing, downloads) goes in `@concurrent` funcs — verified off-main, compiles at iOS 17.0 ✅.
- Only Sendable values cross into `@concurrent` work (`CGImage`, `UIImage`, `Data`, `URL`, value structs ✅).
  Never pass `@Model` objects across actors. Suites calling MainActor helpers are `@MainActor` ✅.

## Project Structure

```
CandleStickLens/                      ← repo root
├── CLAUDE.md · prompts/ · .gitignore
├── CandleStickLens.xcodeproj
├── CandleStickLens/                  ← app target (synchronized folder)
│   ├── App/            CandleStickLensApp (creates MarketStore) · RootTabView (4 tabs, sync lifecycle)
│   ├── Core/
│   │   ├── Design/     Theme · FlatComponents
│   │   ├── Formatting/ INRFormat
│   │   ├── Storage/    VirtualWallet · UserRiskProfile · PaperTrade (+TradeStatus) · PriceSnapshot
│   │   │               ModelContainerFactory · DataSeeder · AppGroup · PreviewSampleData
│   │   ├── Math/       Money · PositionSizer · PnLEngine
│   │   ├── Trading/    TradeDraft · TradeLedger (+PriceAlert, PriceObservation)
│   │   ├── Market/     MarketSymbol · MarketCalendar · DailyBar · DailyBarsParser · BarsSnapshot · CSVTable
│   │   │               StockNamesParser · MarketDataset · MarketDataService · MarketSyncPolicy · BarReplay
│   │   │               ScreenerCSV · ScreenerBuyPlan · MarketStore · PreviewMarketData
│   │   └── Vision/     ImagePreprocessor · PriceScale · PriceAxisOCR · PatternDetector
│   ├── Features/
│   │   ├── Scanner/    ScannerView · ScannerViewModel · OverlayCanvas · OverlayGeometry
│   │   ├── Market/     MarketWatchView · StockDetailView · CandleChartView · MarketUpdateBanner
│   │   ├── Screener/   ScreenerImportView · ScreenerImporter (file importer modifier)
│   │   ├── PaperTrade/ TradeActionSheet · PortfolioDashboardView · UpdatePriceSheet · TradeRowView · DecimalInput
│   │   └── Settings/   SettingsView
│   └── Assets.xcassets
├── CandleStickLensTests/             ← Swift Testing unit tests
└── CandleStickLensUITests/           ← template, untouched
```

## Architecture Rules

- Layers: SwiftUI views → `@Observable` view model / store (Scanner, `MarketStore`) → Core services (`TradeLedger`,
  `PriceAxisOCR`, `PatternDetector`, `MarketDataService`) → SwiftData models / pure engines.
- **`TradeLedger` is the only code that mutates `VirtualWallet`** (cash, capital) or a trade's lifecycle
  (status, exit, price history) — including market auto-updates. Views never do cash math.
- `PositionSizer` and `PnLEngine` are pure, `nonisolated`, deterministic — no SwiftData or UI imports.
  `PnLEngine` takes `TradeFigures` value snapshots built from `PaperTrade`.
- Money is `Double` (spec). Round every stored wallet mutation to paise (`Money.roundToPaise`).
  Tests compare money with tolerance 0.005.
- Exactly one `VirtualWallet` and one `UserRiskProfile`, created by `DataSeeder.seedIfNeeded` (idempotent).
- Navigation: `RootTabView` = `TabView` with `.tabItem` + `.tag` (iOS 18's `Tab` API is unavailable at 17.0).
  Each tab's root view owns its `NavigationStack`; `RootTabView` hosts them directly — never wrap them in a second
  stack. Sheets use `.sheet(item:)` with Identifiable values.
- Scanner / Market / screener → trade hand-off is the `TradeDraft` value. Its `patternType` is a `String`
  (`PatternTag.rawValue` or a screener pattern name) so `Core/Trading` never imports `Core/Vision` types.
- `MarketStore` is created once in the App and injected with `.environment(_:)`; views read it as an **optional**
  `@Environment(MarketStore.self) var market: MarketStore?` so a missing injection can't crash. Previews and render
  harnesses inject `MarketStore.preview` (`PreviewMarketData`: 120 bars per `PreviewSampleData` symbol + NAM-INDIA).
- Attach `.fileImporter` / `.sheet` to screen content, not to toolbar items (`.screenerImporter(isPresented:)`).
- APIs newer than iOS 17 only behind `if #available`; prefer iOS 17 equivalents.
- Every async action shows progress and a readable error (`LocalizedError`). Never swallow errors.
- Number fields are text-backed via `DecimalInput`; never `TextField(value:format:)` with `.decimalPad` (stale values).
- Previews use one long-lived in-memory container, `PreviewSampleData.shared`, compiled in all configurations
  (no `#if DEBUG` — `#Preview` blocks compile in Release too). Every SwiftData-backed `#Preview` injects
  `.modelContainer(PreviewSampleData.shared)`; never read preview models from a temporary container.

## Coordinate Spaces (Scanner + Vision)

- Canonical = **unit image space** (`unitY ∈ [0, 1]`, 0 = top of the orientation-normalised image). Vision → unit:
  `pixelY = cropRect.minY + (1 − box.midY) × cropRect.height`, `unitY = pixelY / imageHeight` (crop-relative boxes,
  bottom-left origin; `cropRect` in top-left pixels). Unit → view through the aspect-fit rect
  (`OverlayGeometry.fittedRect`) — never the container height (letterboxing differs between Kite and TradingView).
- `PriceScale`: `price = slope × unitY + intercept`, `slope < 0`. Trade lines store prices only. Normalise EXIF first.

## SwiftData Schema (summary — source of truth is `Core/Storage/`)

| Model | Fields | Notes |
|-------|--------|-------|
| `VirtualWallet` | `initialCapital`, `availableCash` | Seed ₹1,00,000 / ₹1,00,000; `initialCapital` includes top-ups |
| `UserRiskProfile` | `riskPercentPerTrade` (1.0 = 1%), `defaultRRMultiplier`, `amountPerTrade?` (D18) | Seed 1.0 / 2.0 / nil → ₹10,000 |
| `PaperTrade` | `id` (unique UUID), `symbol`, `patternType`, `entryPrice`, `stopLoss?`, `targetPrice?` (D17), `currentPrice`, `quantity`, `statusRaw` (+ computed `status`), `entryDate`, `exitDate?`, `exitPrice?`, `notes`, `chartImageData?` (`.externalStorage`), `priceHistory` (cascade) | Logic-free |
| `PriceSnapshot` | `timestamp`, `price`, `trade?` (inverse) | Relationship arrays are unordered — sort by timestamp |

- `TradeStatus`: `open`, `closedWin`, `closedLoss` (String raw values, `nonisolated`, Codable, Sendable).
- Predicates compare `statusRaw` with a captured local (`let open = TradeStatus.open.rawValue`) ✅.
- Store: `ModelConfiguration(schema:isStoredInMemoryOnly:groupContainer: .none)` ✅. Tests/previews: in-memory.
- Schema changes must be lightweight-migratable (new fields optional). Optional `stopLoss`/`targetPrice` + new
  `amountPerTrade` migrated a real old store with a trade on iOS 26.5 and 18.5, values kept ✅ — repeat for any change.
- Chart images: downscale to ≤ 2048 px long edge, JPEG quality 0.8, before saving.

## Domain Math (long-only, all ₹)

- `riskAmount = paise(equity × risk% / 100)`; `riskPerShare = paise(entry − SL)`, must be > 0.
- `quantity = floor(riskAmount / riskPerShare + 1e-9)`. Paise rounding is mandatory:
  `floor(1000 / (110.2 − 110.0))` = 4999 on raw doubles, 5000 after rounding ✅.
- No SL (D18): `qty = floor(amount / price + 1e-9)`, capped by cash — ₹10,000 at ₹1,047 → 9 shares, ₹9,423 ✅.
  Screener buys size in list order against the cash left (`ScreenerBuyPlan`).
- `affordableQuantity = min(quantity, floor(availableCash / entry))`; `capitalRequired = paise(qty × entry)`.
- `target(rr) = entry + rr × riskPerShare`; `target1to2` uses rr 2, `target1to3` rr 3; default rr from profile.
- Open: `cash −= paise(qty × entry)`. Close: `cash += paise(qty × exit)`.
- Unrealized = `(LTP − entry) × qty` (open). Realized = `(exit − entry) × qty` (closed).
  Per-trade % = `(price − entry) / entry × 100`.
- `equity = cash + Σ open(qty × currentPrice)`. Invariant: `realized + unrealized = equity − initialCapital`.
- Portfolio realized % = realized / initialCapital × 100; unrealized % = unrealized / Σ open cost basis × 100.
- Win rate per `patternType` = wins / closed trades of that pattern (open trades excluded; 0-closed patterns hidden).
- Alerts (`PriceAlert.evaluate`, only levels that are set): `low ≤ SL` → stop-loss, `high ≥ target` → target; a manual
  LTP passes itself as low and high; a daily bar its own range; both in one bar → stop-loss (worse case).

## Market Data (D16–D19)

- Bars: `https://raw.githubusercontent.com/ifahimkhan/stock-entry/main/data/daily_bars.csv` — `Ticker,Date,Open,High,
  Low,Close,Volume`, 826 tickers × ≤ 500 bars, 27 MB (≈ 7 MB gzip), one block per ticker, oldest first ✅. Names:
  `…/main/Final_data_greater_1000_debt_0.02.csv` (`Stock Name,Ticker,…,Sector`): 807 of 826 named — 19 rows have an
  empty name ✅ (`tickers.csv` covers only 286). `MarketSymbol.normalize` strips `.NS`/`.BO`/`NSE:` everywhere.
- Fetch (`MarketDataService`): `URLSession.download` → `DailyBarsParser` → `BarsSnapshot` (binary plist of raw
  `DailyBar`s) in `Caches/MarketData/`; the CSV is not kept. GitHub's ETag is weak: `If-None-Match` returns 304 only
  with gzip accepted (URLSession's default) ✅. `URLCache` off; one retry if a download stalls ✅; `sync.json` = ETags + times.
- Speed ✅ (Debug, simulators): CSV parse ≈ 6 s on iOS 26.5 — only after a download, in `@concurrent` code; snapshot
  load 0.05–0.07 s at launch; first full sync 4.6 s on iOS 18.5; peak memory +55 MB while syncing.
- Auto-sync (`MarketSyncPolicy`): at launch and on foreground, only if the last check is older than the latest 17:30
  IST (the scanner commits from 16:13 IST on weekdays, never half-day candles). **Sync now**: Market tab, Settings.
- Auto-update (`BarReplay`, pure): per open trade, bars that closed after both its entry and newest snapshot, oldest
  first, stamped 15:30 IST (or now, if earlier) → `TradeLedger.recordPrices`. One Portfolio banner + tab badge for
  crossings; never auto-closes; symbols without data are listed under the open trades.
- Screener CSV (`ScreenerCSV` on `CSVTable`): headers matched case/space-insensitively; BOM, CRLF, quotes, `;`/tab,
  `sep=`, UTF-16, Windows-1252; `Ticker` required; `Close`, `Lower line`, `Upper line`, `Where`, `RSI` optional.
  Pattern from the file name (`29-11-2026-channelascending.csv` → `Channel Ascending`); price = synced close, else CSV.
- Candle chart: Swift Charts, x = bar index (no weekend gaps) labelled with dates, 90–120 bars, lines only for set levels.

## Vision Pipeline

- `PriceAxisOCR`: rightmost 18% of the normalised `CGImage` → `VNRecognizeTextRequest` (`.accurate`, no language
  correction) → `PriceLabelParser` → `AxisTick` → `PriceScale.fit`.
- Parser: strip `₹`, commas, spaces; accept `^\d{1,7}(\.\d{1,2})?$`; reject `:`, `%`, letters (K/M/L/Cr) or signs.
- Fit: pairs with |ΔunitY| ≥ 0.05 → inliers within 0.006 → least squares → drop residuals > 0.004 → refit. Accept
  only with ≥ 3 inliers, slope < 0, span ≥ 0.25; otherwise `nil` → manual two-point calibration. Header LTP and
  RSI/volume scales are outliers; axis last-price labels are inliers ✅. Log-scale charts → manual calibration.
- Screenshot LTP: OCR candidates the user taps; never auto-apply.

## Design System — Flat 2.0

- Colours: profit/long/entry `#10B981`, loss/stop-loss `#EF4444`, target `#3B82F6`,
  border `Color.primary.opacity(0.12)`; surfaces from system grouped backgrounds (dark mode automatic).
- Surfaces: flat fill + 1 pt border, corner radius 12 (`.continuous`). **No shadows, gradients, blur or
  materials** in app-drawn UI.
- Type: SF Pro text styles (Dynamic Type); every ₹ / qty / % uses `.monospacedDigit()`. Spacing 4/8/12/16/24; touch ≥ 44 pt.
- All money text goes through `INRFormat` (✅ on iOS 26.5 + 18.5): `₹1,25,000.00`, `₹1,23,45,678.90`, signed
  `+₹1,250.50` / `-₹500.00` (ASCII hyphen), zero `₹0.00`, percent `+4.58%` / `-1.50%` / `0.00%`, quantity `1,25,000`.
- P&L tint: > 0 profit green, < 0 loss red, 0 secondary. Bar dates: `MarketCalendar.text` (`27 Nov`), always IST.

## Naming Conventions

| Kind | Convention | Example |
|------|-----------|---------|
| Screens / sheets | `<Name>View`, `<Name>Sheet` | `PortfolioDashboardView`, `UpdatePriceSheet` |
| View models | `<Feature>ViewModel` / `<Domain>Store` (`@Observable`) | `ScannerViewModel`, `MarketStore` |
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
- Add SPM packages, analytics, or network calls other than the D16 sync from `ifahimkhan/stock-entry`.
- Mutate wallet cash outside `TradeLedger`, or do money math in views.
- Use enums in `#Predicate`, or pass `@Model` objects across actors.
- Run Vision or the network in unit tests, or fabricate pattern detections / OCR results.
- Use shadows, gradients or materials in app-drawn UI.
- Commit or push unless the user asks; no attribution lines in commits or PR descriptions.

## Prompt File Index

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
| 9 | — (built directly) | Market data sync, Market tab, screener import | P1 | [x] done | 1–8 |

## Out of Scope / Future

- Share Extension: needs the App Group entitlement **and** a deliberate store migration (not a flag flip — D10).
- "Open in CandleStickLens" for CSVs: needs `CFBundleDocumentTypes`, which generated Info.plists can't declare.
- Shorts, charges/taxes, multiple wallets, CloudKit, intraday/live prices, notifications, log-scale OCR, chart zoom,
  trade edit/delete.
- Introduce a `VersionedSchema` + migration plan before the first non-lightweight schema change.

## Change Log

| Date | Change | Prompt |
|------|--------|--------|
| 2026-11-29 | Prompt set generated; decisions D1–D15 recorded; toolchain facts verified by scratch build | — |
| 2026-11-29 | Prompts 1–8 built and merged (PRs #1–#8): app shell, SwiftData, sizing / P&L / ledger, Vision OCR, Portfolio, Scanner, Settings, 63 unit tests green on iOS 26.5 + 18.5 | 1–8 |
| 2026-11-29 | Feature 9 (D16–D19): optional SL/target + amount sizing (old store migrated in place), `Core/Market` (GitHub sync, byte parser, binary snapshot, bar replay), Market tab, stock detail with candles, screener CSV import, Settings sync + amount. Real sync, 304, the owner's CSV and the migration (iOS 26.5 + 18.5) checked in temporary tests (deleted); 73 tests / 115 cases green on both | 9 |
