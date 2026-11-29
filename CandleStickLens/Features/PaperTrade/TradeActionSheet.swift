import SwiftData
import SwiftUI

/// Confirms a planned long trade, sizes it from the risk profile, and executes it through `TradeLedger`.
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
        _stopLossText = State(initialValue: DecimalInput.text(draft.stopLoss))
        _targetText = State(initialValue: DecimalInput.text(draft.targetPrice))
        _quantityText = State(initialValue: draft.quantity > 0 ? String(draft.quantity) : "")
        _quantityEdited = State(initialValue: draft.quantity > 0)
        _notes = State(initialValue: draft.notes)
    }

    // MARK: Derived values

    private var entry: Double? { DecimalInput.parse(entryText) }
    private var stopLoss: Double? { DecimalInput.parse(stopLossText) }
    private var target: Double? { DecimalInput.parse(targetText) }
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

    private var suggestedQuantity: Int? { sizer?.affordableQuantity }
    private var symbolIsValid: Bool { TradeDraft.isValidSymbol(TradeDraft.normalizedSymbol(symbol)) }

    private var levelsAreValid: Bool {
        guard let entry, let stopLoss, let target else { return false }
        return stopLoss > 0 && stopLoss < entry && entry < target
    }

    private var hasEnoughCash: Bool {
        guard let wallet, let sizer else { return false }
        return sizer.capitalRequired(for: quantity) <= wallet.availableCash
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
            levelField("Stop-loss", text: $stopLossText, tint: Theme.loss)
            levelField("Target", text: $targetText, tint: Theme.target)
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
            }
        }
    }

    private var sizingCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Position sizing")
                .font(.headline)
            if let sizer, let profile, let wallet {
                metricRow("Risk (\(Self.percentText(profile.riskPercentPerTrade)) of equity)",
                          INRFormat.currency(sizer.riskAmount))
                metricRow("Risk per share", INRFormat.currency(sizer.riskPerShare))
                metricRow("Suggested quantity", INRFormat.quantity(sizer.affordableQuantity))
                metricRow("Capital required", INRFormat.currency(sizer.capitalRequired(for: quantity)),
                          tint: hasEnoughCash ? nil : Theme.loss)
                metricRow("Available cash", INRFormat.currency(wallet.availableCash))
                metricRow("Max loss at stop-loss", INRFormat.currency(sizer.maxLoss(for: quantity)), tint: Theme.loss)
                if let entry, let stopLoss, let target,
                   let ratio = PositionSizer.rewardToRisk(entry: entry, stopLoss: stopLoss, target: target) {
                    metricRow("Reward : risk", "1 : \(Self.ratioText(ratio))")
                }
            } else {
                Text("Enter a valid entry and stop-loss to size the position.")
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
    private func levelField(_ title: String, text: Binding<String>, tint: Color) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(title)
                .foregroundStyle(tint)
                .frame(minWidth: 96, alignment: .leading)
            Text("₹")
                .foregroundStyle(.secondary)
            TextField("0.00", text: text)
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
        guard let entry, let stopLoss, let target else { return }
        isEditing = false
        let order = TradeDraft(
            id: draft.id,
            symbol: symbol,
            patternType: patternType,
            entryPrice: entry,
            stopLoss: stopLoss,
            targetPrice: target,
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
