import Foundation
import Observation
import SwiftData

/// A stop-loss or target crossing found while recording synced closes.
nonisolated struct MarketCrossing: Sendable, Equatable, Identifiable {
    var symbol: String
    var alert: PriceAlert
    /// The stop-loss or target that was crossed.
    var level: Double?
    /// Trading day of the bar, `yyyymmdd`.
    var day: Int
    var close: Double
    var low: Double
    var high: Double

    var id: String { "\(symbol)-\(day)" }
}

/// What applying synced bars did to the open trades — shown as the Portfolio banner until dismissed.
nonisolated struct MarketUpdate: Sendable, Equatable {
    /// Newest bar day recorded, `yyyymmdd`.
    var latestDay: Int?
    var tradesUpdated: Int
    var closesRecorded: Int
    var crossings: [MarketCrossing]
}

/// The app's market data (D16): loads the cached daily bars, syncs from GitHub at most once a day or on request,
/// and records new daily closes on open trades through `TradeLedger` (never closing them).
///
/// Created once in the App and injected with `.environment(_:)`; views read it as an optional
/// `@Environment(MarketStore.self) var market: MarketStore?`. Previews use `MarketStore.preview`.
@Observable
final class MarketStore {
    enum Phase: Equatable {
        case idle, loading, syncing
    }

    private(set) var dataset: MarketDataset?
    private(set) var phase: Phase = .idle
    /// The last failure, readable as is; cleared when a sync starts.
    private(set) var errorMessage: String?
    /// A non-fatal note from the last sync (e.g. names not refreshed).
    private(set) var notice: String?
    private(set) var lastCheckedAt: Date?
    /// Open-trade symbols the market data doesn't cover — their prices stay manual.
    private(set) var missingSymbols: [String] = []
    /// Closes recorded since the user last dismissed the banner.
    private(set) var update: MarketUpdate?

    @ObservationIgnored private let service: MarketDataService?
    @ObservationIgnored private var hasStarted = false

    init(service: MarketDataService?, dataset: MarketDataset? = nil) {
        self.service = service
        self.dataset = dataset
    }

    /// Deterministic bars for the `PreviewSampleData` symbols; never touches the network or the trades.
    static let preview = MarketStore(service: nil, dataset: PreviewMarketData.dataset)

    var isBusy: Bool { phase != .idle }
    var canSync: Bool { service != nil }

    func quote(for symbol: String) -> MarketQuote? { dataset?.quote(for: symbol) }

    func recentBars(for symbol: String, limit: Int = 120) -> [DailyBar] {
        dataset?.recentBars(for: symbol, limit: limit) ?? []
    }

    // MARK: Lifecycle

    /// Launch: read the cache (works offline), catch open trades up with it, then sync if a day has passed.
    func start(context: ModelContext) async {
        guard !hasStarted, let service else { return }
        hasStarted = true
        lastCheckedAt = service.loadState().lastCheckedAt
        phase = .loading
        dataset = await service.loadCachedDataset()
        phase = .idle
        applyBars(context: context)
        await syncIfDue(context: context)
    }

    /// Automatic sync — at most once a day, after the scanner publishes (`MarketSyncPolicy`) — or whenever nothing is
    /// loaded at all (first launch, or iOS purged the cache).
    func syncIfDue(context: ModelContext, now: Date = .now) async {
        guard hasStarted,
              dataset == nil || MarketSyncPolicy.isAutoSyncDue(lastCheckedAt: lastCheckedAt, now: now)
        else { return }
        await sync(context: context)
    }

    /// **Sync now**: checks GitHub, then records any new closes on open trades.
    func sync(context: ModelContext) async {
        guard let service, phase == .idle else { return }
        phase = .syncing
        errorMessage = nil
        do {
            let result = try await service.sync(hasData: dataset != nil)
            lastCheckedAt = result.state.lastCheckedAt
            notice = result.namesWarning
            if result.bars != nil || result.info != nil {
                dataset = MarketDataset(
                    bars: result.bars ?? dataset?.bars ?? [:],
                    info: result.info ?? dataset?.info ?? [:]
                )
            }
            phase = .idle
            applyBars(context: context)
        } catch {
            phase = .idle
            if (error as? URLError)?.code != .cancelled, !(error is CancellationError) {
                errorMessage = "Sync failed: \(error.localizedDescription)"
            }
        }
    }

    /// Records every daily close newer than each open trade's last price (`BarReplay`) through `TradeLedger`.
    /// Safe to call repeatedly: bars already recorded are skipped.
    func applyBars(context: ModelContext, now: Date = .now) {
        guard let dataset else { return }
        let open = TradeStatus.open.rawValue
        do {
            let trades = try context.fetch(FetchDescriptor<PaperTrade>(predicate: #Predicate { $0.statusRaw == open }))
            let plan = BarReplay.plan(
                trades: trades.map { trade in
                    ReplayTrade(
                        id: trade.id,
                        symbol: trade.symbol,
                        after: max(trade.entryDate, trade.sortedHistory.last?.timestamp ?? trade.entryDate)
                    )
                },
                bars: dataset.bars,
                now: now
            )
            missingSymbols = plan.missingSymbols

            let ledger = TradeLedger(context: context)
            var crossings: [MarketCrossing] = []
            var tradesUpdated = 0
            var closesRecorded = 0
            for trade in trades {
                guard let observations = plan.observations[trade.id] else { continue }
                if let crossing = try ledger.recordPrices(observations, for: trade) {
                    crossings.append(MarketCrossing(
                        symbol: trade.symbol,
                        alert: crossing.alert,
                        level: crossing.alert == .stopLossHit ? trade.stopLoss : trade.targetPrice,
                        day: MarketCalendar.day(of: crossing.observation.timestamp),
                        close: crossing.observation.price,
                        low: crossing.observation.low,
                        high: crossing.observation.high
                    ))
                }
                tradesUpdated += 1
                closesRecorded += observations.count
            }
            guard closesRecorded > 0 else { return }
            let previous = update
            update = MarketUpdate(
                latestDay: [previous?.latestDay, plan.latestDay].compactMap { $0 }.max(),
                tradesUpdated: max(previous?.tradesUpdated ?? 0, tradesUpdated),
                closesRecorded: (previous?.closesRecorded ?? 0) + closesRecorded,
                crossings: (previous?.crossings ?? []) + crossings
            )
        } catch {
            errorMessage = "Open trades weren't updated: \(error.localizedDescription)"
        }
    }

    func dismissUpdate() {
        update = nil
    }
}
