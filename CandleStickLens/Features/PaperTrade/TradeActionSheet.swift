import SwiftData
import SwiftUI

/// Confirms a planned long trade, sizes it, and executes it through `TradeLedger`. Stop-loss and target are optional
/// (D17): with a stop-loss the size comes from the risk profile; without one, from the amount per trade (D18).
struct TradeActionSheet: View {
    let draft: TradeDraft
    var onExecuted: (PaperTrade) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var wallets: [VirtualWallet]
    @Query private var profiles: [UserRiskProfile]
    @Query private var trades: [PaperTrade]

    @State private var symbol: String
    @State private var patternType: String
    @State private var entryText: String
    @State private var stopLossText: String
    @State private var targetText: String
    @State private var quantityText: String
    /// Once the user edits the quantity, level changes stop overwriting it.
    @State private var quantityEdited: Bool
    @State private var notes: String
    @State private var errorMessage: String?
    @State private var executions = 0
    @FocusState private var isEditing: Bool

    init(draft: TradeDraft, onExecuted: @escaping (PaperTrade) -> Void = { _ in }) {
        self.draft = draft
        self.onExecuted = onExecuted
        _symbol = State(initialValue: draft.symbol)
        _patternType = State(initialValue: draft.patternType)
        _entryText = State(initialValue: DecimalInput.text(draft.entryPrice))
        _stopLossText = State(initialValue: draft.stopLoss.map(DecimalInput.text) ?? "")
        _targetText = State(initialValue: draft.targetPrice.map(DecimalInput.text) ?? "")
        _quantityText = State(initialValue: draft.quantity > 0 ? String(draft.quantity) : "")
        _quantityEdited = State(initialValue: draft.quantity > 0)
        _notes = State(initialValue: draft.notes)
    }

    // MARK: Derived values

    private var entry: Double? { DecimalInput.parse(entryText).map(Money.roundToPaise) }
    /// `nil` when blank (no stop-loss) or malformed — `levelsAreValid` tells the two apart.
    private var stopLoss: Double? { DecimalInput.parse(stopLossText).map(Money.roundToPaise) }
    private var target: Double? { DecimalInput.parse(targetText).map(Money.roundToPaise) }
    private var hasStopLoss: Bool { !stopLossText.trimmingCharacters(in: .whitespaces).isEmpty }
    private var hasTarget: Bool { !targetText.trimmingCharacters(in: .whitespaces).isEmpty }
    private var quantity: Int { DecimalInput.parseInt(quantityText) ?? 0 }
    private var wallet: VirtualWallet? { wallets.first }
    private var profile: UserRiskProfile? { profiles.first }

    /// Current equity — the risk base (decision D3).
    private var equity: Double? {
        guard let wallet else { return nil }
        return PnLEngine.summary(
            availableCash: wallet.availableCash,
            initialCapital: wallet.initialCapital,
            trades: trades.map { TradeFigures($0) }
        ).equity
    }

    private var sizer: PositionSizer? {
        guard let wallet, let profile, let equity, let entry, let stopLoss else { return nil }
        return PositionSizer(
            equity: equity,
            riskPercent: profile.riskPercentPerTrade,
            entry: entry,
            stopLoss: stopLoss,
            availableCash: wallet.availableCash,
            rrMultiplier: profile.defaultRRMultiplier
        )
    }

    /// Fixed-amount size (D18) — used only when there is no stop-loss.
    private var amountQuantity: Int? {
        guard !hasStopLoss, let wallet, let profile, let entry else { return nil }
        return PositionSizer.quantity(
            forAmount: profile.resolvedAmountPerTrade, price: entry, availableCash: wallet.availableCash
        )
    }

    /// True when cash, not the amount per trade, limits the fixed-amount size.
    private var amountIsCashConstrained: Bool {
        guard let amountQuantity, let profile, let entry else { return false }
        return amountQuantity < PositionSizer.shares(forAmount: profile.resolvedAmountPerTrade, price: entry)
    }

    private var suggestedQuantity: Int? { sizer?.affordableQuantity ?? amountQuantity }
    private var symbolIsValid: Bool { TradeDraft.isValidSymbol(TradeDraft.normalizedSymbol(symbol)) }

    private var levelsAreValid: Bool {
        guard let entry, !hasStopLoss || stopLoss != nil, !hasTarget || target != nil else { return false }
        return TradeLedger.levelsAreValid(entry: entry, stopLoss: stopLoss, target: target)
    }

    private var capitalRequired: Double? {
        entry.map { PositionSizer.capitalRequired(quantity: quantity, price: $0) }
    }

    private var hasEnoughCash: Bool {
        guard let wallet, let capitalRequired else { return false }
        return capitalRequired <= wallet.availableCash
    }

    private var canExecute: Bool { symbolIsValid && levelsAreValid && quantity >= 1 && hasEnoughCash }

    /// Edits from the field or stepper mark the quantity as user-chosen.
    private var quantityInput: Binding<String> {
        Binding(get: { quantityText }, set: { quantityText = $0; quantityEdited = true })
    }

    private var quantityStepper: Binding<Int> {
        Binding(get: { quantity }, set: { quantityText = String($0); quantityEdited = true })
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            Form {
                instrumentSection
                levelsSection
                positionSection
                Section {
                    sizingCard
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section("Notes") {
                    TextField("Why this setup?", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                        .focused($isEditing)
                }
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Theme.loss)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.canvas)
            .safeAreaInset(edge: .bottom) { executeButton }
            .navigationTitle("Paper Trade")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isEditing = false }
                }
            }
            .onChange(of: suggestedQuantity, initial: true) { _, suggested in
                guard !quantityEdited, let suggested else { return }
                quantityText = String(suggested)
            }
            .sensoryFeedback(.success, trigger: executions)
        }
    }

    private var instrumentSection: some View {
        Section {
            TextField("NSE symbol, e.g. SUZLON", text: $symbol)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($isEditing)
                .onChange(of: symbol) { _, newValue in
                    let uppercased = newValue.uppercased()
                    if uppercased != newValue { symbol = uppercased }
                }
            Picker("Pattern", selection: $patternType) {
                // A screener pattern name ("Channel Ascending") is not a PatternTag; keep it selectable.
                if PatternTag(rawValue: draft.patternType) == nil, !draft.patternType.isEmpty {
                    Text(draft.patternType).tag(draft.patternType)
                }
                ForEach(PatternTag.allCases) { tag in
                    Label(tag.rawValue, systemImage: tag.systemImage).tag(tag.rawValue)
                }
            }
        } header: {
            Text("Instrument")
        } footer: {
            if !symbol.isEmpty, !symbolIsValid {
                Text("Use 1–20 letters, digits, & or -, e.g. SUZLON, M&M or BSE code 500325.")
                    .foregroundStyle(Theme.loss)
            }
        }
    }

    private var levelsSection: some View {
        Section {
            levelField("Entry", text: $entryText, tint: Theme.profit)
            levelField("Stop-loss", text: $stopLossText, tint: Theme.loss, placeholder: "Optional")
            levelField("Target", text: $targetText, tint: Theme.target, placeholder: "Optional")
            if let sizer {
                HStack {
                    Button("Set 1:2") { targetText = DecimalInput.text(sizer.target1to2) }
                    Spacer()
                    Button("Set 1:3") { targetText = DecimalInput.text(sizer.target1to3) }
                }
                .buttonStyle(.borderless)
            }
        } header: {
            Text("Levels")
        } footer: {
            if !levelsAreValid {
                Text("Stop-loss must be below entry, and target above entry.")
                    .foregroundStyle(Theme.loss)
            } else if !hasStopLoss {
                Text("Stop-loss and target are optional. Without a stop-loss the size comes from the amount per trade.")
            }
        }
    }

    private var positionSection: some View {
        Section {
            HStack {
                Text("Quantity")
                Spacer()
                TextField("0", text: quantityInput)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .focused($isEditing)
                    .frame(maxWidth: 110)
                Stepper("Quantity", value: quantityStepper, in: 0...10_000_000)
                    .labelsHidden()
            }
            if quantityEdited, let suggested = suggestedQuantity, suggested != quantity {
                Button("Use suggested \(INRFormat.quantity(suggested))") {
                    quantityEdited = false
                    quantityText = String(suggested)
                }
                .buttonStyle(.borderless)
            }
        } header: {
            Text("Position")
        } footer: {
            if let sizer, sizer.isCashConstrained {
                Text("Capped by available cash — the risk-based size is \(INRFormat.quantity(sizer.quantity)) shares.")
            } else if amountIsCashConstrained, let profile {
                Text("Capped by available cash — \(INRFormat.currency(profile.resolvedAmountPerTrade)) would buy more.")
            }
        }
    }

    private var sizingCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Position sizing")
                .font(.headline)
            if let sizer, let profile, let wallet, let capitalRequired {
                metricRow("Risk (\(Self.percentText(profile.riskPercentPerTrade)) of equity)",
                          INRFormat.currency(sizer.riskAmount))
                metricRow("Risk per share", INRFormat.currency(sizer.riskPerShare))
                metricRow("Suggested quantity", INRFormat.quantity(sizer.affordableQuantity))
                metricRow("Capital required", INRFormat.currency(capitalRequired),
                          tint: hasEnoughCash ? nil : Theme.loss)
                metricRow("Available cash", INRFormat.currency(wallet.availableCash))
                metricRow("Max loss at stop-loss", INRFormat.currency(sizer.maxLoss(for: quantity)), tint: Theme.loss)
                if let entry, let stopLoss, let target,
                   let ratio = PositionSizer.rewardToRisk(entry: entry, stopLoss: stopLoss, target: target) {
                    metricRow("Reward : risk", "1 : \(Self.ratioText(ratio))")
                }
            } else if let amountQuantity, let profile, let wallet, let capitalRequired {
                metricRow("Amount per trade", INRFormat.currency(profile.resolvedAmountPerTrade))
                metricRow("Suggested quantity", INRFormat.quantity(amountQuantity))
                metricRow("Capital required", INRFormat.currency(capitalRequired),
                          tint: hasEnoughCash ? nil : Theme.loss)
                metricRow("Available cash", INRFormat.currency(wallet.availableCash))
                Text("No stop-loss: sized by the amount per trade (Settings). Add a stop-loss to size by risk.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text(hasStopLoss ? "Enter a stop-loss below entry to size the position."
                                 : "Enter a valid entry to size the position.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatCard()
    }

    private var executeButton: some View {
        Button(action: execute) {
            Text("Execute Paper Trade")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: Theme.minTouch)
                .background(
                    RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                        .fill(canExecute ? Theme.profit : Color.secondary.opacity(0.35))
                )
        }
        .disabled(!canExecute)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.s)
        .background(Theme.canvas)
    }

    // MARK: Pieces

    /// Title column, then `₹` right against a field that fills the row (keeps the tap target wide and the
    /// rupee signs aligned in one column).
    private func levelField(
        _ title: String, text: Binding<String>, tint: Color, placeholder: String = "0.00"
    ) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(title)
                .foregroundStyle(tint)
                .frame(minWidth: 96, alignment: .leading)
            Text("₹")
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .keyboardType(.decimalPad)
                .monospacedDigit()
                .focused($isEditing)
        }
    }

    private func metricRow(_ title: String, _ value: String, tint: Color? = nil) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .monospacedDigit()
                .foregroundStyle(tint ?? .primary)
        }
        .font(.subheadline)
    }

    /// Percent units → `1.00%`. `INRFormat` only offers a signed percent; this uses the same `en_IN` locale.
    private static func percentText(_ percent: Double) -> String {
        (percent / 100).formatted(.percent.precision(.fractionLength(2)).locale(INRFormat.locale))
    }

    private static func ratioText(_ ratio: Double) -> String {
        ratio.formatted(.number.precision(.fractionLength(2)).locale(INRFormat.locale))
    }

    // MARK: Actions

    private func execute() {
        guard let entry, levelsAreValid else { return }
        isEditing = false
        let order = TradeDraft(
            id: draft.id,
            symbol: symbol,
            patternType: patternType,
            entryPrice: entry,
            stopLoss: hasStopLoss ? stopLoss : nil,
            targetPrice: hasTarget ? target : nil,
            quantity: quantity,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            chartImageData: draft.chartImageData
        )
        do {
            let trade = try TradeLedger(context: modelContext).open(order)
            errorMessage = nil
            executions += 1
            onExecuted(trade)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    TradeActionSheet(draft: TradeDraft(
        symbol: "SUZLON",
        patternType: PatternTag.bullishHammer.rawValue,
        entryPrice: 52.35,
        stopLoss: 51.15,
        targetPrice: 54.75
    ))
    .modelContainer(PreviewSampleData.shared)
}
