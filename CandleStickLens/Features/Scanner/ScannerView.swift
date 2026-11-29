import PhotosUI
import SwiftData
import SwiftUI
import UIKit

/// Scanner tab: import a chart screenshot, read or calibrate its price axis, place Entry / Stop-loss / Target, pick
/// a pattern, and plan a paper trade.
struct ScannerView: View {
    @State private var model: ScannerViewModel
    @Query private var profiles: [UserRiskProfile]
    @FocusState private var isEditing: Bool

    init(model: ScannerViewModel = ScannerViewModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        NavigationStack {
            content
                .background(Theme.canvas)
                .navigationTitle("Scanner")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbarContent }
                .onChange(of: model.pickerItem) { _, item in model.load(item) }
                .onChange(of: profiles.first?.defaultRRMultiplier, initial: true) { _, multiplier in
                    model.setRRMultiplier(multiplier ?? 2)
                }
                .sheet(item: $model.draft) { draft in
                    TradeActionSheet(draft: draft, onExecuted: { _ in model.reset() })
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch (model.decoded, model.phase) {
        case let (chart?, _):
            workspace(chart)
        case (nil, .analyzing):
            ProgressView("Reading the chart…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case let (nil, .failed(message)):
            ContentUnavailableView {
                Label("Couldn't read that image", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                importButton("Try Another Screenshot")
            }
        default:
            ContentUnavailableView {
                Label("Scan a chart", systemImage: "viewfinder")
            } description: {
                Text("Import a Kite or TradingView screenshot. The price axis is read on-device, then you place entry, stop-loss and target.")
            } actions: {
                importButton("Import Chart")
            }
        }
    }

    private func importButton(_ title: String) -> some View {
        PhotosPicker(selection: $model.pickerItem, matching: .images) {
            Label(title, systemImage: "photo.on.rectangle")
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.target)
    }

    /// The chart sits outside the scroll view, so dragging a line never fights scrolling. Portrait stacks the chart
    /// (≈ 60% of the height) above the controls; landscape puts it beside them so both stay usable.
    private func workspace(_ chart: DecodedChart) -> some View {
        GeometryReader { proxy in
            let canvas = OverlayCanvas(
                image: chart.displayImage,
                lines: model.overlayLines,
                onDrag: { model.drag($0, toUnitY: $1) },
                onNudge: { model.nudge($0, ticks: $1) }
            )
            .padding(Theme.Spacing.s)

            if proxy.size.width > proxy.size.height {
                HStack(spacing: 0) {
                    canvas
                        .frame(width: proxy.size.width * 0.6)
                    Divider()
                    VStack(spacing: 0) {
                        controls
                        planTradeButton
                    }
                }
            } else {
                VStack(spacing: 0) {
                    canvas
                        .frame(height: proxy.size.height * 0.6)
                    Divider()
                    controls
                    planTradeButton
                }
            }
        }
    }

    private var controls: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                statusRow
                switch model.phase {
                case .needsCalibration: calibrationCard
                case .ready: levelsCard
                default: EmptyView()
                }
                patternCard
            }
            .padding(Theme.Spacing.l)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Sections

    @ViewBuilder
    private var statusRow: some View {
        Group {
            switch model.phase {
            case .analyzing:
                HStack(spacing: Theme.Spacing.s) {
                    ProgressView()
                    Text("Reading the price axis…")
                        .foregroundStyle(.secondary)
                }
            case .ready:
                if let fit = model.scaleFit {
                    Label("Price axis detected · \(fit.inlierCount) ticks", systemImage: "checkmark.circle")
                        .foregroundStyle(Theme.profit)
                } else {
                    Label("Calibrated manually", systemImage: "ruler")
                        .foregroundStyle(.secondary)
                }
            case .needsCalibration:
                Label("Calibrate manually", systemImage: "ruler")
                    .foregroundStyle(Theme.target)
            case .empty, .failed:
                EmptyView()
            }
        }
        .font(.subheadline)
    }

    private var calibrationCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Calibrate the price axis")
                .font(.headline)
            Text("Drag the grey lines onto two price levels you can read on the chart, then type those prices.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            priceField("Upper line price", text: $model.upperPriceText)
            priceField("Lower line price", text: $model.lowerPriceText)
            if let error = model.calibrationError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.loss)
            }
            HStack {
                if model.canCancelCalibration {
                    Button("Cancel") { model.cancelCalibration() }
                        .buttonStyle(.bordered)
                }
                Spacer()
                Button("Apply") {
                    isEditing = false
                    model.applyCalibration()
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.target)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatCard()
    }

    private var levelsCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack {
                level("Entry", model.entryPrice, tint: Theme.profit)
                Spacer()
                level("Stop-loss", model.stopLoss, tint: Theme.loss)
                Spacer()
                level("Target", model.targetPrice, tint: Theme.target)
            }
            HStack {
                if let ratio = model.rewardToRisk {
                    Text("Reward : risk  1 : \(Self.number(ratio, digits: 2...2))")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !model.targetLinked {
                    Button("Relink 1:\(Self.number(model.rrMultiplier, digits: 0...1))") { model.relinkTarget() }
                }
            }
            .font(.subheadline)
            Text("Drag the lines on the chart to adjust. Prices snap to ₹0.05.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatCard()
    }

    private var patternCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Pattern")
                .font(.headline)
            if !model.isDetectorAvailable {
                Text("Auto-detect unavailable — pick a pattern")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.s) {
                    ForEach(model.chipPatterns) { tag in
                        let isSelected = tag == model.selectedPattern
                        Button {
                            model.selectedPattern = tag
                        } label: {
                            Pill(text: chipText(tag, isSelected: isSelected), tint: isSelected ? Theme.target : .secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatCard()
    }

    private var planTradeButton: some View {
        Button {
            isEditing = false
            model.planTrade()
        } label: {
            Text("Plan Trade")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: Theme.minTouch)
                .background(
                    RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                        .fill(model.phase == .ready ? Theme.profit : Color.secondary.opacity(0.35))
                )
        }
        .disabled(model.phase != .ready)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.s)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if model.decoded != nil {
            ToolbarItem(placement: .topBarLeading) {
                Button("Recalibrate") { model.beginCalibration() }
                    .disabled(model.phase != .ready)
            }
            ToolbarItem(placement: .topBarTrailing) {
                PhotosPicker(selection: $model.pickerItem, matching: .images) {
                    Label("Replace Chart", systemImage: "photo.badge.plus")
                }
            }
        }
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Done") { isEditing = false }
        }
    }

    // MARK: Pieces

    private func level(_ title: String, _ price: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(tint)
            Text(INRFormat.currency(price))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
    }

    private func priceField(_ placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text("₹")
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .keyboardType(.decimalPad)
                .monospacedDigit()
                .focused($isEditing)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .frame(minHeight: Theme.minTouch)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: Theme.borderWidth)
        )
    }

    private func chipText(_ tag: PatternTag, isSelected: Bool) -> String {
        let check = isSelected ? "✓ " : ""
        guard let detection = model.detections.first(where: { $0.tag == tag }) else { return check + tag.rawValue }
        let confidence = detection.confidence.formatted(.percent.precision(.fractionLength(0)).locale(INRFormat.locale))
        return "\(check)\(tag.rawValue) · \(confidence)"
    }

    private static func number(_ value: Double, digits: ClosedRange<Int>) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).locale(INRFormat.locale))
    }
}

/// Synthetic chart screenshots for previews and checks. Axis labels sit at known prices (₹1,240 … ₹1,200 at unitY
/// 0.10 … 0.70), so the overlay's lines can be checked against them in a tall (Kite-like) and a wide
/// (TradingView-like) shape.
enum ScannerPreviewChart {
    static let ticks = [
        AxisTick(unitY: 0.10, price: 1240), AxisTick(unitY: 0.25, price: 1230), AxisTick(unitY: 0.40, price: 1220),
        AxisTick(unitY: 0.55, price: 1210), AxisTick(unitY: 0.70, price: 1200),
    ]
    static let tallSize = CGSize(width: 1179, height: 2556)
    static let wideSize = CGSize(width: 1920, height: 1080)

    /// A view model showing a synthetic chart, with the axis fitted (`calibrated: true`) or awaiting calibration.
    static func model(size: CGSize, calibrated: Bool = true) -> ScannerViewModel {
        let model = ScannerViewModel()
        let image = render(size: size)
        if let cgImage = image.cgImage {
            let chart = DecodedChart(
                displayImage: image,
                ocrImage: cgImage,
                jpegData: image.jpegData(compressionQuality: 0.8) ?? Data(),
                pixelSize: size
            )
            model.present(chart, fit: calibrated ? PriceScale.fit(ticks) : nil, detections: [])
        }
        return model
    }

    /// Light gridlines at each tick, large right-hand axis labels and a few candles.
    static func render(size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let isTall = size.height > size.width
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            guard let scale = PriceScale.twoPoint(ticks[0], ticks[4]) else { return }

            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: isTall ? 80 : 40, weight: .semibold),
                .foregroundColor: UIColor.darkGray,
            ]
            for tick in ticks {
                let y = tick.unitY * size.height
                UIColor(white: 0.85, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: y - 1, width: size.width, height: 2))
                let label = INRFormat.quantity(Int(tick.price)) as NSString
                let labelSize = label.size(withAttributes: attributes)
                let origin = CGPoint(x: size.width - labelSize.width - size.width * 0.02, y: y - labelSize.height / 2)
                UIColor.white.setFill()
                context.fill(CGRect(origin: origin, size: labelSize).insetBy(dx: -6, dy: 0))
                label.draw(at: origin, withAttributes: attributes)
            }

            let closes: [Double] = [1203, 1208, 1205, 1212, 1218, 1214, 1221, 1226, 1219, 1224, 1230, 1227]
            let plotWidth = size.width * 0.78
            let slot = plotWidth / CGFloat(closes.count)
            var open = 1201.0
            for (index, close) in closes.enumerated() {
                let high = max(open, close) + 2
                let low = min(open, close) - 2
                let x = CGFloat(index) * slot + slot * 0.2
                let color = close >= open ? UIColor.systemGreen : UIColor.systemRed
                color.setFill()
                func y(_ price: Double) -> CGFloat { CGFloat(scale.unitY(forPrice: price)) * size.height }
                context.fill(CGRect(x: x + slot * 0.28, y: y(high), width: max(slot * 0.04, 2), height: y(low) - y(high)))
                context.fill(CGRect(x: x, y: y(max(open, close)), width: slot * 0.6,
                                    height: max(y(min(open, close)) - y(max(open, close)), 2)))
                open = close
            }
        }
    }
}

#Preview("Tall · Kite-like") {
    ScannerView(model: ScannerPreviewChart.model(size: ScannerPreviewChart.tallSize))
        .modelContainer(PreviewSampleData.shared)
}

#Preview("Wide · TradingView-like") {
    ScannerView(model: ScannerPreviewChart.model(size: ScannerPreviewChart.wideSize))
        .modelContainer(PreviewSampleData.shared)
}

#Preview("Calibration") {
    ScannerView(model: ScannerPreviewChart.model(size: ScannerPreviewChart.wideSize, calibrated: false))
        .modelContainer(PreviewSampleData.shared)
}

#Preview("Empty") {
    ScannerView()
        .modelContainer(PreviewSampleData.shared)
}
