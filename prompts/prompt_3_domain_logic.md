# Prompt 3 — Domain Logic: PositionSizer, PnLEngine, TradeLedger

> **Before starting**: Read `CLAUDE.md` (Decisions D1–D5, D14; Domain Math; Concurrency Rules).
> Do not proceed without it.

---

## Role

You are a senior Swift engineer for trading and money logic, precise about floating-point rounding. You are
working inside an existing project. Preserve the architecture. Make only the changes described below.

---

## Goal

Pure `Money`, `PositionSizer` and `PnLEngine` engines, the `TradeDraft` hand-off value, and a `TradeLedger`
that is the only code mutating wallet cash and trade lifecycle exist, compile warning-free, and reproduce
the verified reference fixtures below.

---

## Context Snapshot

- Prompt 2 is done: `VirtualWallet`, `UserRiskProfile`, `PaperTrade` (+ `TradeStatus`, `statusRaw`), `PriceSnapshot`,
  `ModelContainerFactory`, `DataSeeder` in `Core/Storage/`.
- CLAUDE.md → Domain Math is authoritative for every formula. All trades are long-only (D1); no charges (D2).
- Isolation: app types default to `@MainActor`. Engines and value types must be `nonisolated` so plain
  (nonisolated) Swift Testing suites can call them — verified rule.
- Downstream: prompts 5–7 call `TradeLedger`, `PositionSizer`, `PnLEngine`; prompt 6 builds `TradeDraft`;
  prompt 8 asserts the fixtures below.

---

## Task Breakdown

1. **Inspect first** — read every file in `Core/Storage/` and CLAUDE.md → Domain Math. Note the exact model
   property names. Write nothing yet.
2. `Core/Math/Money.swift`
3. `Core/Math/PositionSizer.swift`
4. `Core/Math/PnLEngine.swift`
5. `Core/Trading/TradeDraft.swift`
6. `Core/Trading/TradeLedger.swift`
7. **Validate** — warning gate + unit tests clean; walk the reference fixtures through your code by hand. Mark
   prompt 3 `[x]` in CLAUDE.md and add a Change Log row.

---

## Detailed Requirements

### `Money` — `nonisolated enum`
- `roundToPaise(_ v: Double) -> Double` = `(v * 100).rounded() / 100`.
- `snap(_ v: Double, tick: Double = 0.05) -> Double` = `roundToPaise((v / tick).rounded() * tick)`.
- `isApproximatelyEqual(_ a: Double, _ b: Double, tolerance: Double = 0.005) -> Bool`.

### `PositionSizer` — `nonisolated struct`, `Sendable`, `Equatable`
- `init?(equity:riskPercent:entry:stopLoss:availableCash:rrMultiplier: = 2)` returns `nil` when any input is
  non-finite, `equity ≤ 0`, `riskPercent ≤ 0`, `entry ≤ 0`, `availableCash < 0`, or `riskPerShare ≤ 0` (SL ≥ entry).
- Stored/derived: `riskAmount = roundToPaise(equity × riskPercent / 100)`; `riskPerShare = roundToPaise(entry − stopLoss)`;
  `quantity = Int((riskAmount / riskPerShare + 1e-9).rounded(.down))` — rounding first is mandatory
  (raw doubles give 4999 instead of 5000 for 110.20/110.00).
- `affordableQuantity = min(quantity, Int((availableCash / entry + 1e-9).rounded(.down)))`; `isCashConstrained`.
- `capitalRequired` (for `quantity`, per spec) and `func capitalRequired(for qty: Int) -> Double` (paise-rounded).
- `target1to2`, `target1to3`, `plannedTarget` (rrMultiplier), `func target(forRR rr: Double) -> Double` = `entry + rr × riskPerShare`.
- `func maxLoss(for qty: Int) -> Double`; `static func rewardToRisk(entry:stopLoss:target:) -> Double?` (nil if invalid).

### `PnLEngine` — `nonisolated enum` + value types
- `nonisolated struct TradeFigures: Sendable, Equatable` — `patternType`, `status`, `entryPrice`, `currentPrice`,
  `quantity`, `exitPrice?`; `init(_ trade: PaperTrade)` plus a memberwise init for tests.
- `cashAfterOpening(cash:quantity:entryPrice:)` / `cashAfterClosing(cash:quantity:exitPrice:)` — paise-rounded.
- `unrealizedPnL(_:)`, `unrealizedPercent(_:)` (open only, else `nil`); `realizedPnL(_:)`, `realizedPercent(_:)` (closed only).
- `closingStatus(entryPrice:exitPrice:) -> TradeStatus` — `.closedWin` iff exit > entry (D5).
- `summary(availableCash:initialCapital:trades:) -> PortfolioSummary` with `equity`, `availableCash`, `realizedPnL`,
  `realizedPercentOfCapital`, `unrealizedPnL`, `unrealizedPercentOfCost` (0 when no open cost), `totalPnL`,
  `openCount`, `closedCount`.
- `winRates(_:) -> [PatternWinRate]` (`patternType`, `wins`, `closed`, `rate` 0…1) — closed trades only, sorted
  by `closed` desc then name; patterns with no closed trades omitted.

### `TradeDraft` — `nonisolated struct`, `Identifiable`, `Sendable`, `Equatable`
- `id: UUID`, `symbol`, `patternType: String`, `entryPrice`, `stopLoss`, `targetPrice`, `quantity: Int`, `notes`,
  `chartImageData: Data?`.
- `static func normalizedSymbol(_:) -> String` (trim + uppercase); `static func isValidSymbol(_:) -> Bool` —
  `^[A-Z0-9&-]{1,20}$` (SUZLON, BHARATBIJ, BERGEPAINT, M&M, BAJAJ-AUTO, BSE code 500325).

### `TradeLedger` — `struct` holding `let context: ModelContext` (MainActor by default)
- `nonisolated enum LedgerError: LocalizedError, Equatable` — `walletMissing`, `invalidSymbol`, `invalidLevels`,
  `invalidQuantity`, `insufficientCash(required: Double, available: Double)`, `invalidPrice`, `tradeNotOpen`,
  `invalidAmount`; `errorDescription` is user-facing and formats money with `INRFormat`.
- `nonisolated enum PriceAlert: Equatable, Sendable { case stopLossHit, targetHit }`.
- `wallet() throws -> VirtualWallet`, `riskProfile() throws -> UserRiskProfile`.
- `open(_ draft: TradeDraft) throws -> PaperTrade` — validate **everything before mutating**: symbol, levels
  (finite, > 0, `stopLoss < entry < target`), quantity ≥ 1, `capitalRequired ≤ availableCash`. Then deduct via
  `cashAfterOpening`, insert the trade (normalized symbol) plus an initial `PriceSnapshot(price: entry)`, `save()`.
- `recordPrice(_ price: Double, for trade: PaperTrade, at date: Date = .now) throws -> PriceAlert?` — trade must be
  open and price > 0; append a snapshot, set `currentPrice`, `save()`; return `.stopLossHit` if `price ≤ stopLoss`,
  `.targetHit` if `price ≥ targetPrice`, else `nil`.
- `close(_ trade: PaperTrade, at exitPrice: Double, on date: Date = .now) throws` — open + price > 0; credit via
  `cashAfterClosing`; set `exitPrice`, `exitDate`, `currentPrice`, `status = closingStatus(…)`; append a final snapshot; `save()`.
- `topUp(_ amount: Double) throws` — amount > 0 and finite: `initialCapital += amount`, `availableCash += amount` (paise).
- `reset(capital: Double) throws` — capital > 0: fetch all `PaperTrade` and `context.delete` each one (the verified
  cascade path — not batch `delete(model:)`), set `initialCapital = availableCash = capital`, `save()`.

---

## Reference Fixtures (verified 2026-11-29 — prompt 8 asserts these)

- Equity ₹1,00,000, risk 1%, entry 52.35, SL 51.15 → riskAmount 1,000, riskPerShare 1.20, quantity 833,
  capitalRequired 43,607.55, T(1:2) 54.75, T(1:3) 55.95. With availableCash ₹20,000 → affordableQuantity 382.
- Entry 110.20, SL 110.00, risk ₹1,000 → quantity 5000 (raw-double floor would give 4999).
- Open 833 @ 52.35 from ₹1,00,000 → cash 56,392.45. Close @ 54.75 → cash 1,01,999.20, realized 1,999.20 (+4.58%).
  Close @ 52.35 instead → cash returns to exactly 1,00,000.00 and status `.closedLoss`.
- LTP 53.00 while open → unrealized 541.45 (+1.24%), equity 1,00,541.45 (= initial + unrealized).

---

## Output Specification

| Action | File path | Contents |
|--------|-----------|----------|
| CREATE | `CandleStickLens/Core/Math/Money.swift` | rounding + tick snap |
| CREATE | `CandleStickLens/Core/Math/PositionSizer.swift` | sizing engine |
| CREATE | `CandleStickLens/Core/Math/PnLEngine.swift` | `TradeFigures`, `PortfolioSummary`, `PatternWinRate`, engine |
| CREATE | `CandleStickLens/Core/Trading/TradeDraft.swift` | hand-off value + symbol rules |
| CREATE | `CandleStickLens/Core/Trading/TradeLedger.swift` | ledger, `LedgerError`, `PriceAlert` |
| MODIFY | `CLAUDE.md` | index status + Change Log row |

Show **only these files** in your output.

---

## Constraints

- Do NOT modify models, `ModelContainerFactory`, `DataSeeder`, UI files, or `project.pbxproj`.
- Do NOT import SwiftUI/UIKit in `Core/Math` or `Core/Trading`; `PositionSizer` and `PnLEngine` must not import SwiftData.
- Do NOT reference `PatternTag` (prompt 4) — `patternType` stays a `String`.
- Do NOT write tests here (prompt 8 owns `CandleStickLensTests/`).
- Keep explanations to 2–3 sentences. If a formula seems ambiguous, follow CLAUDE.md or ask — don't invent.

---

## Success Criteria

- [ ] Warning gate prints only `** TEST BUILD SUCCEEDED **`; existing tests still pass
- [ ] `PositionSizer`, `PnLEngine`, `Money`, `TradeDraft`, `LedgerError`, `PriceAlert` are `nonisolated`
- [ ] Every wallet mutation goes through `TradeLedger` and is paise-rounded
- [ ] A failed `open`/`close`/`topUp`/`reset` leaves wallet and trades unchanged
- [ ] Hand-walking the reference fixtures yields exactly the listed numbers

Show only changed/created files.
