import SwiftData
import SwiftUI

/// The buy order window: sizes a long paper trade and executes it through `TradeLedger` with a swipe (D20).
///
/// Stop-loss and target are optional (D17): with a stop-loss the size comes from the risk profile; without one, from
/// the amount per trade (D18). Opened from the Scanner (with the chart screenshot attached), a watchlist stock, a
/// holding's **Add**, or a screener pattern.
struct OrderSheet: View {
    let draft: TradeDraft
    var onExecuted: (PaperTrade) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(MarketStore.self) private var market: MarketStore?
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
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case symbol, quantity, price, stopLoss, target, notes
    }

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
    private var normalizedSymbol: String { TradeDraft.normalizedSymbol(symbol) }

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
    private var symbolIsValid: Bool { TradeDraft.isValidSymbol(normalizedSymbol) }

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

    /// Edits from the field mark the quantity as user-chosen.
    private var quantityInput: Binding<String> {
        Binding(get: { quantityText }, set: { quantityText = $0; quantityEdited = true })
    }

    /// The draft's pattern first when it isn't a `PatternTag` (a screener name such as "Channel Ascending").
    private var patternChoices: [String] {
        let tags = PatternTag.allCases.map(\.rawValue)
        guard !draft.patternType.isEmpty, !tags.contains(draft.patternType) else { return tags }
        return [draft.patternType] + tags
    }

    /// "NSE · Close 27 Nov ₹1,047.00" when the market data has the symbol.
    private var quoteCaption: String? {
        guard symbolIsValid, let quote = market?.quote(for: normalizedSymbol) else { return nil }
        return "Close \(MarketCalendar.text(quote.date)) \(INRFormat.currency(quote.close))"
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    if draft.symbol.isEmpty { symbolField }
                    quantityAndPrice
                    levelsBlock
                    patternBlock
                    sizingBlock
                    LabeledField(label: "Notes", isFocused: focusedField == .notes) {
                        TextField("Why this setup?", text: $notes, axis: .vertical)
                            .lineLimit(1...4)
                            .focused($focusedField, equals: .notes)
                    }
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(Theme.loss)
                    }
                }
                .padding(Theme.Spacing.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.canvas)
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .safeAreaInset(edge: .bottom, spacing: 0) { footer }
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: suggestedQuantity, initial: true) { _, suggested in
                guard !quantityEdited, let suggested else { return }
                quantityText = String(suggested)
            }
            .sensoryFeedback(.success, trigger: executions)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                Text("Buy \(normalizedSymbol.isEmpty ? "—" : normalizedSymbol)")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("× \(INRFormat.quantity(quantity)) Qty")
                    .font(.subheadline)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer()
                Button(focusedField == nil ? "Cancel" : "Done") {
                    if focusedField == nil { dismiss() } else { focusedField = nil }
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: Theme.minTouch)
            }
            HStack(spacing: Theme.Spacing.s) {
                Text("NSE")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.8), lineWidth: 1))
                Text(quoteCaption ?? "Longterm · CNC")
                    .font(.caption)
                    .monospacedDigit()
            }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        .padding(.bottom, Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.buy)
        .accessibilityElement(children: .contain)
    }

    private var symbolField: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            LabeledField(label: "Symbol", isFocused: focusedField == .symbol,
                         isInvalid: !symbol.isEmpty && !symbolIsValid) {
                TextField("NSE symbol, e.g. SUZLON", text: $symbol)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .symbol)
                    .onChange(of: symbol) { _, newValue in
                        let uppercased = newValue.uppercased()
                        if uppercased != newValue { symbol = uppercased }
                    }
            }
            if !symbol.isEmpty, !symbolIsValid {
                Text("Use 1–20 letters, digits, & or -, e.g. SUZLON, M&M or BSE code 500325.")
                    .font(.caption)
                    .foregroundStyle(Theme.loss)
            }
        }
    }

    private var quantityAndPrice: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                LabeledField(label: "Qty.", isFocused: focusedField == .quantity, isInvalid: quantityEdited && quantity < 1) {
                    TextField("0", text: quantityInput)
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .quantity)
                }
                LabeledField(label: "Price", prefix: "₹", isFocused: focusedField == .price, isInvalid: entry == nil || entry == 0) {
                    TextField("0.00", text: $entryText)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .price)
                }
            }
            HStack(spacing: Theme.Spacing.s) {
                if let suggested = suggestedQuantity {
                    Text("Suggested \(INRFormat.quantity(suggested)) · \(sizer == nil ? "amount per trade" : "risk-based")")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    if quantityEdited, suggested != quantity {
                        Button("Use suggested") {
                            quantityEdited = false
                            quantityText = String(suggested)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: Theme.minTouch)
                    }
                }
            }
            if let sizer, sizer.isCashConstrained {
                Text("Capped by available cash — the risk-based size is \(INRFormat.quantity(sizer.quantity)) shares.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if amountIsCashConstrained, let profile {
                Text("Capped by available cash — \(INRFormat.currency(profile.resolvedAmountPerTrade)) would buy more.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var levelsBlock: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Stop-loss & target")
                    .font(.subheadline.weight(.semibold))
                Text("Optional")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                LabeledField(label: "Stop-loss", prefix: "₹", isFocused: focusedField == .stopLoss,
                             isInvalid: hasStopLoss && !levelsAreValid) {
                    TextField("Optional", text: $stopLossText)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .stopLoss)
                }
                LabeledField(label: "Target", prefix: "₹", isFocused: focusedField == .target,
                             isInvalid: hasTarget && !levelsAreValid) {
                    TextField("Optional", text: $targetText)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .target)
                }
            }
            if let sizer {
                HStack(spacing: Theme.Spacing.s) {
                    Text("Target at")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button { targetText = DecimalInput.text(sizer.target1to2) } label: {
                        Pill(text: "1:2  \(INRFormat.currency(sizer.target1to2))", tint: Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: Theme.minTouch)
                    Button { targetText = DecimalInput.text(sizer.target1to3) } label: {
                        Pill(text: "1:3  \(INRFormat.currency(sizer.target1to3))", tint: Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: Theme.minTouch)
                }
            }
            if !levelsAreValid {
                Text("Stop-loss must be below the price, and target above it.")
                    .font(.caption)
                    .foregroundStyle(Theme.loss)
            } else if !hasStopLoss {
                Text("Without a stop-loss the size comes from the amount per trade.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var patternBlock: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Pattern")
                .font(.subheadline.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.s) {
                    ForEach(patternChoices, id: \.self) { choice in
                        Button { patternType = choice } label: {
                            Pill(text: choice, tint: Theme.accent, isSelected: choice == patternType)
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: Theme.minTouch)
                        .accessibilityAddTraits(choice == patternType ? .isSelected : [])
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var sizingBlock: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Position size")
                .font(.subheadline.weight(.semibold))
            if let sizer, let profile {
                metricRow("Risk (\(Self.percentText(profile.riskPercentPerTrade)) of equity)",
                          INRFormat.currency(sizer.riskAmount))
                metricRow("Risk per share", INRFormat.currency(sizer.riskPerShare))
                metricRow("Max loss at stop-loss", INRFormat.currency(sizer.maxLoss(for: quantity)), tint: Theme.loss)
                if let entry, let stopLoss, let target,
                   let ratio = PositionSizer.rewardToRisk(entry: entry, stopLoss: stopLoss, target: target) {
                    metricRow("Reward : risk", "1 : \(Self.ratioText(ratio))")
                }
            } else if amountQuantity != nil, let profile {
                metricRow("Amount per trade", INRFormat.currency(profile.resolvedAmountPerTrade))
                Text("No stop-loss: sized by the amount per trade (Account). Add a stop-loss to size by risk.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(hasStopLoss ? "Enter a stop-loss below the price to size the position."
                                 : "Enter a valid price to size the position.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: Theme.Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                footerFigure("Required", capitalRequired.map(INRFormat.currency) ?? "—",
                             tint: hasEnoughCash || quantity == 0 ? .primary : Theme.loss)
                Spacer()
                footerFigure("Available", wallet.map { INRFormat.currency($0.availableCash) } ?? "—",
                             alignment: .trailing)
            }
            SwipeToConfirm(title: "Swipe to buy", tint: Theme.buy, isEnabled: canExecute, action: execute)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
        .background(Theme.canvas)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: Pieces

    private func footerFigure(_ title: String, _ value: String, tint: Color = .primary,
                              alignment: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .accessibilityElement(children: .combine)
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
        guard let entry, levelsAreValid, canExecute else { return }
        focusedField = nil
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

#Preview("Scanner plan") {
    OrderSheet(draft: TradeDraft(
        symbol: "SUZLON",
        patternType: PatternTag.bullishHammer.rawValue,
        entryPrice: 52.35,
        stopLoss: 51.15,
        targetPrice: 54.75
    ))
    .environment(MarketStore.preview)
    .modelContainer(PreviewSampleData.shared)
}

#Preview("No stop-loss") {
    OrderSheet(draft: TradeDraft(symbol: "NAM-INDIA", patternType: "Channel Ascending", entryPrice: 1_047))
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}
