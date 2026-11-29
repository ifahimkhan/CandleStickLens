# Prompt 5 — Paper-Trade UI: Trade Sheet, Portfolio, Update Price

> **Before starting**: Read `CLAUDE.md` (Design System, Architecture Rules, Domain Math, D1–D5, D14, D15).
> Do not proceed without it.

---

## Role

You are a senior SwiftUI engineer (iOS 17, SwiftData `@Query`, Flat 2.0 design). You are working inside an
existing project. Preserve the architecture. Make only the changes described below.

---

## Goal

A user can execute a paper trade from a `TradeDraft`, see portfolio metrics, pattern win-rate pills and
Open/Closed lists, update an open position's LTP (typed or OCR'd from a screenshot), get stop-loss/target
alerts, and close the trade — with every cash change going through `TradeLedger`.

---

## Context Snapshot

- Uses (do not modify): `TradeDraft`, `TradeLedger`, `LedgerError`, `PriceAlert` (prompt 3); `PositionSizer`,
  `PnLEngine`, `TradeFigures`, `Money` (3); `PriceAxisOCR.priceCandidates`, `ImagePreprocessor`, `PatternTag` (4);
  `Theme`, `flatCard`, `MetricTile`, `Pill`, `INRFormat` (1); `PreviewSampleData` (2).
- `RootTabView` shows a placeholder for the Portfolio tab — replace it with `PortfolioDashboardView()`.
- Long-only (D1): entry tinted `Theme.profit`, stop-loss `Theme.loss`, target `Theme.target`.
- Downstream: prompt 6 presents `TradeActionSheet(draft:onExecuted:)` from the Scanner.

---

## Task Breakdown

1. **Inspect first** — read the files listed above; write down the exact API names you will call. Do not change them.
2. `Features/PaperTrade/TradeRowView.swift`
3. `Features/PaperTrade/TradeActionSheet.swift`
4. `Features/PaperTrade/UpdatePriceSheet.swift`
5. `Features/PaperTrade/PortfolioDashboardView.swift`
6. Swap the Portfolio placeholder in `App/RootTabView.swift` (one-line change); if no tab uses `PlaceholderTab` anymore, delete it.
7. **Validate** — warning gate + unit tests clean; every `#Preview` injects `.modelContainer(PreviewSampleData.shared)`
   (sheets use `PreviewSampleData.sampleOpenTrade`). Mark prompt 5 `[x]` in CLAUDE.md and add a Change Log row.

---

## Detailed Requirements

### `TradeActionSheet(draft: TradeDraft, onExecuted: (PaperTrade) -> Void = { _ in })`
- `NavigationStack` + `Form` with Cancel in the toolbar. Fields: Symbol (uppercased live,
  `.textInputAutocapitalization(.characters)`, `.autocorrectionDisabled()`, inline validation via
  `TradeDraft.isValidSymbol`, placeholder "e.g. SUZLON"), Pattern (`Picker` over `PatternTag`, bound to the
  raw-value string), Entry / Stop-Loss / Target (`TextField(value:format:)`, `.decimalPad`, ₹ label), Quantity
  (`Stepper` + numeric field), Notes.
- Sizing card (`flatCard`) from `PositionSizer` using equity (`PnLEngine.summary` over `@Query` data), the profile's
  risk %, and available cash: risk amount, risk/share, suggested qty, capital required vs available cash, R:R.
  Buttons "Set 1:2" / "Set 1:3" write `target1to2` / `target1to3` into Target.
- Quantity defaults to `affordableQuantity`; when levels change, re-suggest unless the user edited quantity
  manually. Show "Capped by available cash" when `isCashConstrained`; show invalid-level messages (D1).
- Primary button **Execute Paper Trade** — full width, `Theme.profit` fill, white label, 44 pt min height,
  disabled while invalid → `TradeLedger(context: modelContext).open(…)`; on success `.sensoryFeedback(.success, …)`,
  call `onExecuted`, dismiss; on failure show the `LedgerError` message inline (no crash, no silent failure).

### `PortfolioDashboardView`
- Owns its `NavigationStack`, titled "Portfolio"; `RootTabView` hosts it directly (no second stack).
- `@Query` wallets and trades (`entryDate` desc); `PnLEngine.summary` + `winRates` on `TradeFigures`.
- Header 2×2 grid of `MetricTile`: Virtual Equity; Available Cash; Realized P&L (₹ + % of capital);
  Unrealized P&L (₹ + % of cost). P&L values tinted with `Theme.pnlColor`.
- Win-rate pills: horizontal `ScrollView` of `Pill` like `Bullish Hammer · 67% (2/3)`; tint `profit` when ≥ 50 %
  else `loss`; hidden when nothing is closed.
- Segmented `Picker`: **Open Positions** | **Closed History** → `LazyVStack` of `TradeRowView` in `flatCard`s on
  `Theme.canvas`. Tapping an open row presents `UpdatePriceSheet` via `.sheet(item:)`; closed rows are display-only (D14).
- Empty states with `ContentUnavailableView`, e.g. "No open positions — scan a chart in the Scanner tab to plan a trade."

### `TradeRowView(trade: PaperTrade)`
- Symbol (headline) + pattern (caption); `833 × ₹52.35`; LTP (open) or exit price (closed); P&L ₹ and %
  (signed, tinted); status `Pill` (Open / Win / Loss). All numbers `.monospacedDigit()`.
- Accessibility: `.accessibilityElement(children: .combine)` with a spoken summary ("SUZLON, open, up ₹541.45").

### `UpdatePriceSheet(trade: PaperTrade)`
- Header card: symbol, Entry / SL / Target (tinted), current LTP, unrealized P&L; chart thumbnail from
  `chartImageData` when present; the last 10 snapshots from `sortedHistory`, newest first (time + ₹ price).
- LTP field + **Save LTP** → `ledger.recordPrice`. A returned `PriceAlert` raises `.alert`: "Stop-loss hit" /
  "Target reached", message "LTP ₹X crossed SL ₹Y" (or target), actions **Close at ₹X** and **Keep Open**.
- **Import Screenshot** (`PhotosPicker`) → `ImagePreprocessor.decode` → `PriceAxisOCR().priceCandidates(in:near:
  trade.currentPrice)` → tappable candidate `Pill`s that only fill the LTP field (never auto-save). Show a
  `ProgressView` while running and "No prices found — type the LTP" when empty. Cancel on dismiss.
- Close card: exit price (prefilled with LTP) with a realized P&L preview; **Close Trade at ₹X** (`Theme.loss`
  outline) → `confirmationDialog` → `ledger.close` → dismiss.

---

## Output Specification

| Action | File path | Contents |
|--------|-----------|----------|
| CREATE | `CandleStickLens/Features/PaperTrade/TradeRowView.swift` | row component |
| CREATE | `CandleStickLens/Features/PaperTrade/TradeActionSheet.swift` | execute flow |
| CREATE | `CandleStickLens/Features/PaperTrade/UpdatePriceSheet.swift` | LTP update, alerts, close |
| CREATE | `CandleStickLens/Features/PaperTrade/PortfolioDashboardView.swift` | dashboard |
| MODIFY | `CandleStickLens/App/RootTabView.swift` | Portfolio tab → `PortfolioDashboardView()` |
| MODIFY | `CLAUDE.md` | index status + Change Log row |

Show **only these files** in your output.

---

## Constraints

- Do NOT do cash math or set status/exit fields in views — call `TradeLedger`; use `PositionSizer`/`PnLEngine` for numbers.
- Do NOT add trade delete/edit (D14). No shadows, gradients, materials; no `List` row chrome that adds shadows.
- Do NOT modify Core files, other tabs, or `project.pbxproj`. iOS 17 APIs only.
- Keep explanations to 2–3 sentences. If an API from prompts 2–4 is missing or differs, stop and report it.

---

## Success Criteria

- [ ] Warning gate prints only `** TEST BUILD SUCCEEDED **`; unit tests pass
- [ ] Executing deducts `qty × entry`; closing credits `qty × exit` (visible in Available Cash)
- [ ] SL/target crossings raise the alert; OCR candidates never auto-apply
- [ ] Every ₹/qty/% is `INRFormat` + `.monospacedDigit()`; colours follow D1/D11
- [ ] Previews render for all four views with `PreviewSampleData.shared`

Show only changed/created files.
