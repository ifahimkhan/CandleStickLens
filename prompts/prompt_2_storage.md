# Prompt 2 — SwiftData Storage, Container & Seeding

> **Before starting**: Read `CLAUDE.md` (Decisions D6, D10, D14; SwiftData Schema; Concurrency Rules).
> Do not proceed without it.

---

## Role

You are a senior iOS persistence engineer (SwiftData, Swift 6 strict concurrency). You are working inside an
existing project. Preserve the architecture. Make only the changes described below.

---

## Goal

Four SwiftData models plus `TradeStatus` exist; the app creates its `ModelContainer` in the app sandbox
(`groupContainer: .none`), idempotently seeds one `VirtualWallet` (₹1,00,000) and one `UserRiskProfile`
(1% risk, 1:2) on first launch, and previews have an in-memory sample container.

---

## Context Snapshot

- Prompt 1 is done: `App/CandleStickLensApp.swift` (`@main`, `WindowGroup { RootTabView() }`), `Core/Design/*`,
  `Core/Formatting/INRFormat.swift`; iOS 17.0, Swift 6, app target default MainActor isolation.
- Verified on 2026-11-29 (Swift 6, iOS 26.5 + 18.5 sims): `@Attribute(.unique)`, `.externalStorage`,
  cascade relationship with explicit inverse (inverse auto-set on append), a `#Predicate` on `statusRaw` with a
  captured local constant, and `ModelConfiguration(…, groupContainer: .none)` all compile and behave correctly.
- `@Model` classes are usable from nonisolated code; enums must still be declared `nonisolated`.
- Downstream: prompt 3 `TradeLedger` mutates these models; prompts 5–7 use `@Query` and `PreviewSampleData`;
  prompt 8 tests `DataSeeder` and uses `ModelContainerFactory.make(inMemory: true)`.

---

## Task Breakdown

1. **Inspect first** — read `App/CandleStickLensApp.swift`, `App/RootTabView.swift`, and CLAUDE.md → SwiftData Schema.
   Confirm `Core/Storage/` does not exist yet. Write nothing yet.
2. **Models** — one file per model in `Core/Storage/` (requirements below).
3. **ModelContainerFactory** — single place that builds the schema and containers.
4. **DataSeeder** — idempotent first-launch seeding.
5. **AppGroup** — constant + reachability check (no entitlement).
6. **PreviewSampleData** — in-memory container with realistic data for `#Preview`.
7. **Wire the app** — container creation + seeding in `CandleStickLensApp`.
8. **Validate** — warning gate + unit-test command clean; mark prompt 2 `[x]` in CLAUDE.md and add a Change Log row.

---

## Detailed Requirements

### Models (`@Model final class`, explicit `init`, no business logic)
- `VirtualWallet`: `initialCapital: Double`, `availableCash: Double`.
- `UserRiskProfile`: `riskPercentPerTrade: Double` (percent units: `1.0` = 1%), `defaultRRMultiplier: Double`.
- `PaperTrade` (`PaperTrade.swift`):
  - `@Attribute(.unique) var id: UUID`, `symbol`, `patternType: String`, `entryPrice`, `stopLoss`, `targetPrice`,
    `currentPrice`, `quantity: Int`, `var statusRaw: String`, `entryDate: Date`, `exitDate: Date?`, `exitPrice: Double?`,
    `notes: String`, `@Attribute(.externalStorage) var chartImageData: Data?`,
    `@Relationship(deleteRule: .cascade, inverse: \PriceSnapshot.trade) var priceHistory: [PriceSnapshot] = []`.
  - Computed `var status: TradeStatus { get set }` mapping `statusRaw` (unknown raw → `.open`); `var isOpen: Bool`;
    `var sortedHistory: [PriceSnapshot]` (timestamp ascending — relationship arrays are unordered).
  - `init(symbol:patternType:entryPrice:stopLoss:targetPrice:quantity:notes: = "", chartImageData: = nil, entryDate: = .now)`
    sets `currentPrice = entryPrice`, status `.open`, exit fields `nil`, new `UUID`.
- `TradeStatus` (same file): `nonisolated enum TradeStatus: String, Codable, CaseIterable, Sendable { case open, closedWin, closedLoss }`
  with `displayName` ("Open", "Win", "Loss").
- `PriceSnapshot`: `timestamp: Date`, `price: Double`, `var trade: PaperTrade?`; `init(price:timestamp: = .now)`.

### `ModelContainerFactory.swift`
- `enum ModelContainerFactory` (MainActor by default is fine).
- `static let schema = Schema([VirtualWallet.self, UserRiskProfile.self, PaperTrade.self, PriceSnapshot.self])`.
- `static func make(inMemory: Bool = false) throws -> ModelContainer` using
  `ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, groupContainer: .none)`.
- Doc comment on `.none` (D10): a future App Group entitlement must not silently move the store; moving it is a
  deliberate migration step.

### `DataSeeder.swift`
- `enum DataSeeder` with `defaultCapital = 100_000`, `defaultRiskPercent = 1.0`, `defaultRRMultiplier = 2.0`.
- `static func seedIfNeeded(in context: ModelContext) throws` — insert a wallet only if
  `try context.fetchCount(FetchDescriptor<VirtualWallet>()) == 0` (initial = cash = 1,00,000); insert a profile
  only if none exists (independently); `save()` only when something was inserted.

### `AppGroup.swift`
- `nonisolated enum AppGroup { static let identifier = "group.com.ifahimkhan.candlesticklens" }`
- `static var isContainerReachable: Bool` → `FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:) != nil`.
- No entitlements file, no `CODE_SIGN_ENTITLEMENTS` change (D10).

### `PreviewSampleData.swift` (compiled in all configurations — no `#if DEBUG`)
- `enum PreviewSampleData { static let shared: ModelContainer = makeContainer() }` — ONE long-lived in-memory,
  seeded container (a fresh container per call deallocates under its models and crashes previews), holding
  2 open trades (`SUZLON` "Bullish Hammer", `BHARATBIJ` "Channel Breakout") and 3 closed
  (`BERGEPAINT` win, one more win, one loss), 2–4 snapshots each.
- Wallet cash must satisfy CLAUDE.md → Domain Math: `1,00,000 − Σ open cost + Σ realized` (paise-rounded).
- `static var sampleOpenTrade: PaperTrade` — fetched from `shared.mainContext`, so sheet previews and their
  `TradeLedger` writes hit the same container. Previews inject `.modelContainer(PreviewSampleData.shared)`.
- On failure use `fatalError` with the error description (preview-only code path).

### App wiring (`App/CandleStickLensApp.swift`)
- `let container: ModelContainer`, created in `init()` via `ModelContainerFactory.make()`, then
  `try DataSeeder.seedIfNeeded(in: container.mainContext)`.
- Store creation/seed failure is unrecoverable → `fatalError("…\(error)")` with the underlying error.
- `WindowGroup { RootTabView() }.modelContainer(container)`.

---

## Output Specification

| Action | File path | Contents |
|--------|-----------|----------|
| CREATE | `CandleStickLens/Core/Storage/VirtualWallet.swift` | model |
| CREATE | `CandleStickLens/Core/Storage/UserRiskProfile.swift` | model |
| CREATE | `CandleStickLens/Core/Storage/PaperTrade.swift` | model + `TradeStatus` |
| CREATE | `CandleStickLens/Core/Storage/PriceSnapshot.swift` | model |
| CREATE | `CandleStickLens/Core/Storage/ModelContainerFactory.swift` | schema + containers |
| CREATE | `CandleStickLens/Core/Storage/DataSeeder.swift` | idempotent seed |
| CREATE | `CandleStickLens/Core/Storage/AppGroup.swift` | App Group constant |
| CREATE | `CandleStickLens/Core/Storage/PreviewSampleData.swift` | preview container |
| MODIFY | `CandleStickLens/App/CandleStickLensApp.swift` | container + seeding |
| MODIFY | `CLAUDE.md` | index status + Change Log row |

Show **only these files** in your output.

---

## Constraints

- Do NOT add entitlements, CloudKit, `VersionedSchema`, `ModelActor`, or UserDefaults/`@AppStorage`.
- Do NOT put validation, cash math or status transitions in models — that is `TradeLedger` (prompt 3).
- Do NOT use enum properties inside `#Predicate`; compare `statusRaw` to a captured local constant.
- Do NOT edit `RootTabView`, the design system, `INRFormat`, or `project.pbxproj`.
- Keep explanations to 2–3 sentences. If unsure, ask instead of guessing.

---

## Success Criteria

- [ ] Warning gate prints only `** TEST BUILD SUCCEEDED **`; unit tests still pass
- [ ] Models match the CLAUDE.md schema table field-for-field (plus `statusRaw` and the `trade` inverse)
- [ ] Seeding twice leaves exactly one wallet (₹1,00,000 / ₹1,00,000) and one profile (1.0, 2.0)
- [ ] Store uses `groupContainer: .none`; no entitlements added
- [ ] `PreviewSampleData.shared` is a single static container and satisfies the cash invariant

Show only changed/created files.
