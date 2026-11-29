# Prompt 1 — Architecture, Design System & ₹ Formatting

> **Before starting**: Read `CLAUDE.md` for stack, the Decisions table, concurrency rules and naming.
> Do not proceed without it.

---

## Role

You are a senior iOS architect (SwiftUI, Swift 6, Xcode 26). You are working in a fresh Xcode 26.5
template. Preserve the project structure. Make only the changes described below.

---

## Goal

The project builds warning-free in Swift 6 mode for iOS 17.0, the app entry lives in `App/`, launch shows
a three-tab `RootTabView` with placeholders, and the Flat 2.0 design tokens/components and the `en_IN`
₹ formatter exist for every later prompt.

---

## Context Snapshot

- Template files: `CandleStickLens/CandleStickLensApp.swift` (`@main` → `ContentView`),
  `CandleStickLens/ContentView.swift` (hello world), `CandleStickLensTests/CandleStickLensTests.swift` (one Swift Testing example).
- `CandleStickLens.xcodeproj/project.pbxproj` contains `IPHONEOS_DEPLOYMENT_TARGET = 26.5;` ×4 (project + unit-test
  configs) and `SWIFT_VERSION = 5.0;` ×6 (3 targets × Debug/Release). Folders are synchronized groups.
- Decisions in force: D7 (iOS 17.0), D8 (Swift 6), D9 (accept system Liquid Glass; no Info.plist keys), D11, D15.
- Downstream: prompts 2–8 use `Theme`, `FlatComponents`, `INRFormat`; prompts 5, 6, 7 each replace one
  placeholder tab in `RootTabView`.

---

## Task Breakdown

1. **Inspect first** — read the three template Swift files; `grep -n "IPHONEOS_DEPLOYMENT_TARGET\|SWIFT_VERSION"`
   on `project.pbxproj`. Confirm the counts above. Write nothing yet.
2. **Build settings** — exact-string replacements in `project.pbxproj` only:
   `IPHONEOS_DEPLOYMENT_TARGET = 26.5;` → `IPHONEOS_DEPLOYMENT_TARGET = 17.0;` (expect 4) and
   `SWIFT_VERSION = 5.0;` → `SWIFT_VERSION = 6.0;` (expect 6). Re-grep: zero `26.5` / `5.0` left.
   This exact edit was verified to build and pass tests on the iOS 26.5 and 18.5 simulators.
3. **App entry** — `git mv CandleStickLens/CandleStickLensApp.swift CandleStickLens/App/CandleStickLensApp.swift`;
   its `WindowGroup` shows `RootTabView()`. `git rm CandleStickLens/ContentView.swift`.
4. **RootTabView** — create it per the requirements below.
5. **Design system** — create `Theme.swift` and `FlatComponents.swift`.
6. **Formatting** — create `INRFormat.swift`.
7. **Repo hygiene** — add a root `.gitignore`: `xcuserdata/`, `DerivedData/`, `build/`, `*.xcresult`, `.DS_Store`.
   Do not untrack files that are already tracked.
8. **Validate** — run the CLAUDE.md warning gate and unit-test commands; both must be clean. Then mark prompt 1
   `[x]` in the CLAUDE.md index and add one Change Log row.

---

## Detailed Requirements

### `App/RootTabView.swift`
- `enum AppTab: Hashable { case scanner, portfolio, settings }`; `@State private var selection: AppTab = .scanner`.
- `TabView(selection:)` using `.tabItem { Label(…) }` + `.tag(…)` — no iOS 18 `Tab` API.
  Scanner `viewfinder`, Portfolio `chart.line.uptrend.xyaxis`, Settings `gearshape`.
- Each tab hosts `PlaceholderTab(title:)` directly; `private struct PlaceholderTab` owns its `NavigationStack` and renders
  a `ContentUnavailableView` ("Coming soon") with the tab title as navigation title. Add `#Preview`.

### `Core/Design/Theme.swift` — `nonisolated enum Theme`
- Static colours built from RGB components (no runtime hex parsing): `profit` #10B981 (16,185,129),
  `loss` #EF4444 (239,68,68), `target` #3B82F6 (59,130,246), `border` = `Color.primary.opacity(0.12)`,
  `surface` = `Color(uiColor: .secondarySystemGroupedBackground)`, `canvas` = `Color(uiColor: .systemGroupedBackground)`.
- `static func pnlColor(_ value: Double) -> Color` — > 0 `profit`, < 0 `loss`, 0 `.secondary`.
- `enum Spacing { xs 4, s 8, m 12, l 16, xl 24 }`; `cornerRadius = 12`; `borderWidth = 1`; `minTouch = 44`.

### `Core/Design/FlatComponents.swift`
- `FlatCardModifier` + `extension View { func flatCard(padding: CGFloat = Theme.Spacing.l) -> some View }`:
  `surface` fill, `RoundedRectangle(cornerRadius: 12, style: .continuous)` with 1 pt `strokeBorder(Theme.border)`.
  No shadow, gradient or material.
- `MetricTile(title: String, value: String, subtitle: String? = nil, tone: Color? = nil)` — caption title in
  `.secondary`, value `.title3.weight(.semibold).monospacedDigit()` tinted by `tone`, optional subtitle; wrapped in `flatCard`.
- `Pill(text: String, tint: Color)` — capsule, tint at 12% opacity fill, 1 pt tint border, `.footnote.monospacedDigit()`,
  min height 28.
- `#Preview` showing all three in light and dark (`.preferredColorScheme`).

### `Core/Formatting/INRFormat.swift` — `nonisolated enum INRFormat`
- Fixed `static let locale = Locale(identifier: "en_IN")`; currency code `INR`; 2 fraction digits; ignore device locale.
- `currency(_:)` → `₹1,25,000.00`, `₹1,23,45,678.90`.
- `signedCurrency(_:)` → `+₹1,250.50`, `-₹500.00`, zero `₹0.00` — Currency style `.sign(strategy: .always(showZero: false))`.
- `signedPercent(_ percent: Double)` takes percent units (4.5845 → `+4.58%`, -1.5 → `-1.50%`, 0 → `0.00%`) — divide by
  100, then `.percent.precision(.fractionLength(2))` with `.sign(strategy: .always(includingZero: false))`.
  Note the asymmetry: Currency uses `showZero:`, Percent uses `includingZero:` (verified).
- `quantity(_ value: Int)` → `1,25,000`.
- Verified 2026-11-29: plain ₹ output on iOS simulators; signed / percent / quantity strings via macOS Foundation
  (same ICU data). Prompt 8 asserts all of them on iOS.

---

## Output Specification

| Action | File path | Contents |
|--------|-----------|----------|
| MODIFY | `CandleStickLens.xcodeproj/project.pbxproj` | the two build-setting replacements only |
| MOVE + MODIFY | `CandleStickLens/App/CandleStickLensApp.swift` | `@main`, `WindowGroup { RootTabView() }` |
| DELETE | `CandleStickLens/ContentView.swift` | — |
| CREATE | `CandleStickLens/App/RootTabView.swift` | `AppTab`, `TabView`, placeholders |
| CREATE | `CandleStickLens/Core/Design/Theme.swift` | tokens |
| CREATE | `CandleStickLens/Core/Design/FlatComponents.swift` | `flatCard`, `MetricTile`, `Pill` |
| CREATE | `CandleStickLens/Core/Formatting/INRFormat.swift` | ₹ / % / quantity formatting |
| CREATE | `.gitignore` | Xcode ignores |
| MODIFY | `CLAUDE.md` | index status + one Change Log row |

Show **only these files** in your output.

---

## Constraints

- Do NOT touch any other `project.pbxproj` line, schemes, `Assets.xcassets`, or the UI-test sources.
- Do NOT add file references to the pbxproj — synchronized folders pick files up automatically.
- Do NOT create files or folders that belong to later prompts (Storage, Math, Trading, Vision, Features).
- Do NOT add Info.plist keys, entitlements, or SPM packages. No shadows, gradients or materials.
- Keep explanations to 2–3 sentences. If anything is unclear, stop and ask rather than guessing.

---

## Success Criteria

- [ ] pbxproj: 4× `IPHONEOS_DEPLOYMENT_TARGET = 17.0;`, 6× `SWIFT_VERSION = 6.0;`, nothing else changed
- [ ] Warning gate prints only `** TEST BUILD SUCCEEDED **`
- [ ] Unit-test command prints `** TEST SUCCEEDED **`
- [ ] `RootTabView` has exactly three tabs in order Scanner, Portfolio, Settings
- [ ] `INRFormat` code paths produce the verified strings above
- [ ] No `ContentView.swift`; app entry is under `App/`

Show only changed/created files.
