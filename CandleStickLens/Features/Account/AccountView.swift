import SwiftData
import SwiftUI

/// Account tab (D21, formerly Settings): the paper account header, funds (top-up and reset through `TradeLedger`),
/// risk per trade and default reward : risk, the amount per stock for trades without a stop-loss, market-data sync,
/// the App Group prepared for a future Share Extension, and the paper-trading disclaimer.
struct AccountView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var profiles: [UserRiskProfile]
    @Query private var wallets: [VirtualWallet]
    @Query private var trades: [PaperTrade]

    @State private var topUpText = ""
    @State private var resetText = DecimalInput.text(DataSeeder.defaultCapital)
    @State private var isConfirmingReset = false
    @State private var capitalNotice: String?
    @State private var capitalError: String?
    @State private var completedChanges = 0
    @FocusState private var isEditing: Bool

    private static let topUpPresets: [Double] = [10_000, 50_000, 100_000]

    private var wallet: VirtualWallet? { wallets.first }

    /// Current equity — the base for risk per trade (decision D3).
    private var equity: Double {
        guard let wallet else { return 0 }
        return PnLEngine.summary(
            availableCash: wallet.availableCash,
            initialCapital: wallet.initialCapital,
            trades: trades.map { TradeFigures($0) }
        ).equity
    }

    private var topUpAmount: Double? { DecimalInput.parse(topUpText).flatMap { $0 > 0 ? $0 : nil } }
    private var resetCapital: Double? { DecimalInput.parse(resetText).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                accountHeader
                capitalSection
                if let profile = profiles.first {
                    RiskSettingsSection(profile: profile, equity: equity)
                    AmountSettingsSection(profile: profile, isEditing: $isEditing)
                }
                MarketDataSection()
                shareExtensionSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.canvas)
            .tint(Theme.accent)
            .navigationTitle("Account")
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isEditing = false }
                }
            }
            .sensoryFeedback(.success, trigger: completedChanges)
            .confirmationDialog("Reset the virtual portfolio?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
                if let capital = resetCapital {
                    Button("Reset to \(INRFormat.currency(Money.roundToPaise(capital)))", role: .destructive) {
                        reset(to: capital)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let capital = resetCapital {
                    Text(resetMessage(capital))
                }
            }
        }
    }

    // MARK: Sections

    private var accountHeader: some View {
        Section {
            HStack(spacing: Theme.Spacing.m) {
                Text("PT")
                    .font(.headline)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Theme.accent.opacity(0.12)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Paper trading")
                        .font(.headline)
                    Text("Virtual account")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let wallet {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Available")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        money(wallet.availableCash)
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .padding(.vertical, Theme.Spacing.xs)
        }
    }

    private var capitalSection: some View {
        Section {
            if let wallet {
                LabeledContent("Initial capital (incl. top-ups)") { money(wallet.initialCapital) }
                LabeledContent("Available cash") { money(wallet.availableCash) }
                LabeledContent("Virtual equity") { money(equity) }
            }
            // Rows with several controls give each button an explicit style; otherwise a Form row is one tap
            // target and a tap anywhere fires every button in it.
            HStack(spacing: Theme.Spacing.xs) {
                Text("Top up")
                    .frame(minWidth: 96, alignment: .leading)
                Text("₹")
                    .foregroundStyle(.secondary)
                TextField("Amount", text: $topUpText)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                    .focused($isEditing)
                Button("Add", action: topUp)
                    .buttonStyle(.borderless)
                    .disabled(topUpAmount == nil)
            }
            HStack(spacing: Theme.Spacing.s) {
                ForEach(Self.topUpPresets, id: \.self) { preset in
                    Button(SettingsFormat.wholeRupees(preset)) { topUpText = DecimalInput.text(preset) }
                        .buttonStyle(.bordered)
                        .tint(Theme.accent)
                        .monospacedDigit()
                }
            }
            HStack(spacing: Theme.Spacing.xs) {
                Text("Reset to")
                    .frame(minWidth: 96, alignment: .leading)
                Text("₹")
                    .foregroundStyle(.secondary)
                TextField("Starting capital", text: $resetText)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                    .focused($isEditing)
                Button("Reset…", role: .destructive) {
                    isEditing = false
                    isConfirmingReset = true
                }
                .buttonStyle(.borderless)
                .tint(Theme.loss)
                .disabled(resetCapital == nil)
            }
            if let capitalNotice {
                Label(capitalNotice, systemImage: "checkmark.circle")
                    .font(.footnote)
                    .foregroundStyle(Theme.profit)
            }
            if let capitalError {
                Label(capitalError, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.loss)
            }
        } header: {
            Text("Funds")
        } footer: {
            Text("Top-ups raise initial capital as well as cash, so P&L percentages stay honest. Reset deletes every trade and starts again.")
        }
    }

    private var shareExtensionSection: some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("App Group ID")
                Text(AppGroup.identifier)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            // D10: no App Group entitlement ships in this build. Update this row when the entitlement is added.
            LabeledContent("Entitlement", value: "Not configured")
            LabeledContent("Container reachable", value: AppGroup.isContainerReachable ? "Yes" : "No")
        } header: {
            Text("Share Extension (future)")
        } footer: {
            Text("Reachability is what the system reports for this ID. Trades stay in the app's own storage until a Share Extension migration ships.")
        }
    }

    private var aboutSection: some View {
        Section("About") {
            Text("Daily prices sync from your stock-entry repository on GitHub; everything else stays on this device. Simulated paper trades only — not investment advice.")
                .font(.subheadline)
            LabeledContent("Version") {
                Text("\(Self.bundleValue("CFBundleShortVersionString")) (\(Self.bundleValue("CFBundleVersion")))")
                    .monospacedDigit()
            }
        }
    }

    // MARK: Pieces

    private func money(_ value: Double) -> some View {
        Text(INRFormat.currency(value))
            .monospacedDigit()
    }

    private func resetMessage(_ capital: Double) -> String {
        let amount = INRFormat.currency(Money.roundToPaise(capital))
        switch trades.count {
        case 0: return "There are no trades. Capital will be set to \(amount)."
        case 1: return "This deletes 1 trade and sets capital to \(amount)."
        default: return "This deletes all \(trades.count) trades and sets capital to \(amount)."
        }
    }

    private static func bundleValue(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "—"
    }

    // MARK: Actions

    private func topUp() {
        guard let amount = topUpAmount else { return }
        isEditing = false
        do {
            try TradeLedger(context: modelContext).topUp(amount)
            capitalError = nil
            capitalNotice = "Added \(INRFormat.currency(Money.roundToPaise(amount))) to capital and cash."
            topUpText = ""
            completedChanges += 1
        } catch {
            capitalNotice = nil
            capitalError = error.localizedDescription
        }
    }

    private func reset(to capital: Double) {
        do {
            try TradeLedger(context: modelContext).reset(capital: capital)
            capitalError = nil
            capitalNotice = "Portfolio reset to \(INRFormat.currency(Money.roundToPaise(capital))) with no trades."
            completedChanges += 1
        } catch {
            capitalNotice = nil
            capitalError = error.localizedDescription
        }
    }
}

/// Risk steppers bound straight to the `UserRiskProfile` (not cash, so no ledger involved). Each change is saved
/// immediately, so it persists even if the app is closed before SwiftData's autosave runs.
private struct RiskSettingsSection: View {
    @Bindable var profile: UserRiskProfile
    let equity: Double

    @Environment(\.modelContext) private var modelContext
    @State private var saveError: String?

    /// `riskPercent × equity / 100`, in paise.
    private var riskAmount: Double { Money.roundToPaise(profile.riskPercentPerTrade * equity / 100) }

    var body: some View {
        Section {
            Stepper(value: $profile.riskPercentPerTrade, in: 0.25...5.0, step: 0.25) {
                LabeledContent("Risk per trade") {
                    Text(SettingsFormat.percent(profile.riskPercentPerTrade))
                        .monospacedDigit()
                }
            }
            Stepper(value: $profile.defaultRRMultiplier, in: 1.0...5.0, step: 0.5) {
                LabeledContent("Default reward : risk") {
                    Text("1 : \(SettingsFormat.number(profile.defaultRRMultiplier, digits: 1...1))")
                        .monospacedDigit()
                }
            }
            Text("≈ \(INRFormat.currency(riskAmount)) at risk per trade at current equity")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if let saveError {
                Label(saveError, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.loss)
            }
        } header: {
            Text("Risk per trade")
        } footer: {
            Text("New trades risk this share of current equity, and the target line starts at this reward multiple.")
        }
        .onChange(of: profile.riskPercentPerTrade) { save() }
        .onChange(of: profile.defaultRRMultiplier) { save() }
    }

    private func save() {
        do {
            try modelContext.save()
            saveError = nil
        } catch {
            saveError = "Couldn't save the risk settings: \(error.localizedDescription)"
        }
    }
}

/// Amount per stock for trades without a stop-loss (D18): screener buys and plain paper trades. Saved explicitly
/// (the decimal pad has no Return key), into the `UserRiskProfile` — not cash, so no ledger involved.
private struct AmountSettingsSection: View {
    let profile: UserRiskProfile
    let isEditing: FocusState<Bool>.Binding

    @Environment(\.modelContext) private var modelContext
    @State private var amountText: String
    @State private var notice: String?
    @State private var saveError: String?

    init(profile: UserRiskProfile, isEditing: FocusState<Bool>.Binding) {
        self.profile = profile
        self.isEditing = isEditing
        _amountText = State(initialValue: DecimalInput.text(profile.resolvedAmountPerTrade))
    }

    private var amount: Double? { DecimalInput.parse(amountText).flatMap { $0 > 0 ? Money.roundToPaise($0) : nil } }

    var body: some View {
        Section {
            HStack(spacing: Theme.Spacing.xs) {
                Text("Per stock")
                    .frame(minWidth: 96, alignment: .leading)
                Text("₹")
                    .foregroundStyle(.secondary)
                TextField("Amount", text: $amountText)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                    .focused(isEditing)
                Button("Save", action: save)
                    .buttonStyle(.borderless)
                    .disabled(amount == nil || amount == profile.resolvedAmountPerTrade)
            }
            if let notice {
                Label(notice, systemImage: "checkmark.circle")
                    .font(.footnote)
                    .foregroundStyle(Theme.profit)
            }
            if let saveError {
                Label(saveError, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.loss)
            }
        } header: {
            Text("Trades without a stop-loss")
        } footer: {
            Text("Screener buys and trades without a stop-loss invest this amount per stock: quantity = amount ÷ price, rounded down.")
        }
    }

    private func save() {
        guard let amount else { return }
        isEditing.wrappedValue = false
        profile.amountPerTrade = amount
        do {
            try modelContext.save()
            saveError = nil
            notice = "New trades without a stop-loss invest \(INRFormat.currency(amount)) per stock."
        } catch {
            notice = nil
            saveError = "Couldn't save the amount: \(error.localizedDescription)"
        }
    }
}

/// Sync status and **Sync now** for the daily prices from GitHub (D16).
private struct MarketDataSection: View {
    @Environment(MarketStore.self) private var market: MarketStore?
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        Section {
            LabeledContent("Source") {
                Link("stock-entry on GitHub", destination: MarketDataSource.repository)
            }
            LabeledContent("Latest close") {
                Text(market?.dataset?.latestDate.map { MarketCalendar.text($0, withYear: true) } ?? "—")
                    .monospacedDigit()
            }
            LabeledContent("Stocks") {
                Text(INRFormat.quantity(market?.dataset?.quotes.count ?? 0))
                    .monospacedDigit()
            }
            LabeledContent("Last checked") {
                if let lastCheckedAt = market?.lastCheckedAt {
                    Text(lastCheckedAt, format: .relative(presentation: .named))
                } else {
                    Text("Never")
                }
            }
            HStack {
                Button("Sync Now") {
                    guard let market else { return }
                    Task { await market.sync(context: modelContext) }
                }
                .disabled(market == nil || market?.isBusy == true || market?.canSync == false)
                if market?.phase == .syncing {
                    Spacer()
                    ProgressView()
                        .accessibilityLabel("Syncing")
                }
            }
            if let errorMessage = market?.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.loss)
            }
            if let notice = market?.notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Market data")
        } footer: {
            Text("Syncs by itself once a day after 17:30 IST, when the scanner has published the NSE close, or with Sync Now. Saved on this device, so the app works offline between syncs. Open trades get each new close; syncing never closes a trade.")
        }
    }
}

/// Unsigned number formats in the fixed `en_IN` locale. `INRFormat` only offers signed percentages;
/// `OrderSheet` and `PortfolioView` carry similar local helpers — candidates to move into `INRFormat`.
private enum SettingsFormat {
    /// Percent units → `1.00%`.
    static func percent(_ percent: Double) -> String {
        (percent / 100).formatted(.percent.precision(.fractionLength(2)).locale(INRFormat.locale))
    }

    static func number(_ value: Double, digits: ClosedRange<Int>) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).locale(INRFormat.locale))
    }

    /// `₹10,000` — whole rupees for the top-up preset chips.
    static func wholeRupees(_ value: Double) -> String {
        value.formatted(.currency(code: "INR").precision(.fractionLength(0)).locale(INRFormat.locale))
    }
}

#Preview {
    AccountView()
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}
