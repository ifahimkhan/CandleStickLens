# Prompt 7 — Settings: Risk, Virtual Capital, App Group

> **Before starting**: Read `CLAUDE.md` (Design System, Architecture Rules, D3, D10, D14).
> Do not proceed without it.

---

## Role

You are a senior SwiftUI engineer (iOS 17, SwiftData `@Bindable`/`@Query`, Flat 2.0). You are working inside an
existing project. Preserve the architecture. Make only the changes described below.

---

## Goal

The Settings tab lets the user edit risk % per trade and the default R:R, top up or reset virtual capital
(through `TradeLedger`), see the App Group configuration prepared for a future Share Extension, and read the
offline / paper-trading disclaimer.

---

## Context Snapshot

- Uses (do not modify): `UserRiskProfile`, `VirtualWallet`, `PaperTrade`, `AppGroup` (prompt 2);
  `TradeLedger.topUp` / `reset(capital:)`, `LedgerError`, `PnLEngine`, `PositionSizer`, `Money` (3);
  `Theme`, `flatCard`, `MetricTile`, `INRFormat` (1); `PreviewSampleData` (2).
- Editing the risk profile directly through `@Bindable` is allowed (it is not cash). Any wallet change goes
  through `TradeLedger` — never assign `availableCash` / `initialCapital` in the view.
- D10: the App Group is a constant only — no entitlement, store stays in the app sandbox (`groupContainer: .none`).
- `RootTabView` shows a Settings placeholder — replace it with `SettingsView()`.

---

## Task Breakdown

1. **Inspect first** — read the files above and `App/RootTabView.swift`; note exact API names. Write nothing yet.
2. `Features/Settings/SettingsView.swift` with the sections below.
3. Swap the Settings placeholder in `RootTabView` (one-line change); if no tab uses `PlaceholderTab` anymore, delete it.
4. **Validate** — warning gate + unit tests clean; `#Preview` injects `.modelContainer(PreviewSampleData.shared)`.
   Mark prompt 7 `[x]` in CLAUDE.md and add a Change Log row.

---

## Detailed Requirements

### Layout
- `NavigationStack` → `Form` titled "Settings"; section footers explain consequences in one sentence.
- All numbers `.monospacedDigit()` and formatted with `INRFormat`; flat styling (no shadows/materials).

### 1. Risk per trade
- `Stepper` for `riskPercentPerTrade`: 0.25…5.00 step 0.25, label "Risk per trade" with value "1.00%".
- `Stepper` for `defaultRRMultiplier`: 1.0…5.0 step 0.5, value shown as "1 : 2.0".
- Helper line: "≈ ₹1,000 at risk per trade at current equity" — equity via `PnLEngine.summary`, amount via
  `riskPercent × equity / 100` paise-rounded (`Money.roundToPaise`).

### 2. Virtual capital
- Read-only rows: Initial capital (incl. top-ups), Available cash, Virtual equity.
- **Top up**: amount field (`.decimalPad`) plus preset buttons ₹10,000 / ₹50,000 / ₹1,00,000 → `ledger.topUp(amount)`;
  success feedback (`.sensoryFeedback(.success, …)`), inline `LedgerError` message on failure.
- **Reset**: amount field defaulting to ₹1,00,000 → `confirmationDialog` with the message "This deletes all N
  trades and sets capital to ₹X." (N from `@Query` count) → `ledger.reset(capital:)`. Destructive role, `Theme.loss` tint.

### 3. Share Extension (future)
- App Group ID `AppGroup.identifier` in monospaced text with `.textSelection(.enabled)`.
- "Container reachable: Yes / No" from `AppGroup.isContainerReachable`.
- Footer: "Trades stay in the app's own storage until a Share Extension migration ships." No entitlement changes.

### 4. About
- "Works 100 % offline · No market-data APIs · Simulated paper trades only — not investment advice."
- App version and build from `Bundle.main` (`CFBundleShortVersionString`, `CFBundleVersion`).

---

## Output Specification

| Action | File path | Contents |
|--------|-----------|----------|
| CREATE | `CandleStickLens/Features/Settings/SettingsView.swift` | settings screen |
| MODIFY | `CandleStickLens/App/RootTabView.swift` | Settings tab → `SettingsView()` |
| MODIFY | `CLAUDE.md` | index status + Change Log row |

Show **only these files** in your output.

---

## Constraints

- Do NOT add entitlements, `CODE_SIGN_ENTITLEMENTS`, or move the SwiftData store (D10).
- Do NOT mutate wallet fields outside `TradeLedger`; do NOT add trade deletion besides Reset (D14).
- Do NOT add UserDefaults/`@AppStorage`, packages, or Info.plist keys. Do NOT touch Core files or other tabs.
- Keep explanations to 2–3 sentences. If an upstream API is missing or differs, stop and report it.

---

## Success Criteria

- [ ] Warning gate prints only `** TEST BUILD SUCCEEDED **`; unit tests pass
- [ ] Risk % and R:R edits persist and immediately change the TradeActionSheet suggestion
- [ ] Top-up raises both initial capital and cash; Reset (after confirmation) leaves zero trades and the chosen capital
- [ ] App Group section is read-only and honest about entitlement status

Show only changed/created files.
