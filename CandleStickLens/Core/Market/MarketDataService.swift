import Foundation

/// The owner's public scanner repository — the app's only network source (D16).
nonisolated enum MarketDataSource {
    static let repository = URL(string: "https://github.com/ifahimkhan/stock-entry")!
    /// `Ticker,Date,Open,High,Low,Close,Volume`, ~826 tickers × 500 daily bars, updated after each NSE session.
    static let dailyBars = URL(
        string: "https://raw.githubusercontent.com/ifahimkhan/stock-entry/main/data/daily_bars.csv"
    )!
    /// Names and sectors for every ticker in `dailyBars`.
    static let names = URL(
        string: "https://raw.githubusercontent.com/ifahimkhan/stock-entry/main/Final_data_greater_1000_debt_0.02.csv"
    )!
}

/// Sync bookkeeping, saved as JSON next to the cached files (no UserDefaults).
nonisolated struct MarketSyncState: Codable, Sendable, Equatable {
    var barsETag: String?
    var namesETag: String?
    /// Last check that reached GitHub, whether or not the data had changed.
    var lastCheckedAt: Date?
    /// Last time new daily bars were downloaded.
    var lastChangedAt: Date?
}

/// What one sync brought back. `bars` / `info` are `nil` when that file was unchanged (HTTP 304).
nonisolated struct MarketSyncResult: Sendable {
    var bars: [String: [DailyBar]]?
    var info: [String: StockInfo]?
    /// Set when the names file couldn't be refreshed; prices still synced.
    var namesWarning: String?
    var state: MarketSyncState
}

nonisolated enum MarketDataError: LocalizedError, Equatable {
    case notHTTP
    case httpStatus(Int)
    case unreadableNames

    var errorDescription: String? {
        switch self {
        case .notHTTP:
            "GitHub sent an unexpected response. Try again later."
        case let .httpStatus(code):
            "GitHub answered HTTP \(code). Check the stock-entry repository, then try again."
        case .unreadableNames:
            "The company-name file has no Ticker or Stock Name column."
        }
    }
}

/// Downloads the daily bars and names from GitHub into `Caches/MarketData/` and reads them back.
///
/// Downloads stream to disk (`URLSession.download`) and use `If-None-Match` with the stored ETag, so an unchanged
/// file costs one small 304 response; `URLCache` is bypassed because it could answer for GitHub and hide the 304.
/// A downloaded CSV is parsed once and kept as a `BarsSnapshot`, which later launches read back quickly — the CSV
/// itself is not kept. Every file-heavy step runs in a `@concurrent` function.
nonisolated struct MarketDataService: Sendable {
    let directory: URL
    let session: URLSession

    /// The app's service: `Caches/MarketData/` — re-downloadable data, so it stays out of backups.
    static func live() -> MarketDataService {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 300
        return MarketDataService(
            directory: caches.appending(path: "MarketData", directoryHint: .isDirectory),
            session: URLSession(configuration: configuration)
        )
    }

    /// Parsed bars from the last download (`BarsSnapshot`).
    var barsFile: URL { directory.appending(path: "daily_bars.snapshot") }
    var namesFile: URL { directory.appending(path: "names.csv") }
    var stateFile: URL { directory.appending(path: "sync.json") }

    /// The saved sync state; empty when there is none yet. A corrupt file reads as empty, which only means the
    /// next sync downloads everything again.
    func loadState() -> MarketSyncState {
        guard let data = try? Data(contentsOf: stateFile) else { return MarketSyncState() }
        return (try? JSONDecoder().decode(MarketSyncState.self, from: data)) ?? MarketSyncState()
    }

    /// Reads the cached bars and names; `nil` when nothing usable has been downloaded yet (then sync in full).
    @concurrent
    func loadCachedDataset() async -> MarketDataset? {
        guard let bars = BarsSnapshot.read(from: barsFile), !bars.isEmpty else { return nil }
        let names = (try? Data(contentsOf: namesFile)).flatMap(StockNamesParser.parse) ?? [:]
        return MarketDataset(bars: bars, info: names)
    }

    /// Checks GitHub for new bars and names. Pass `hasData: false` when nothing is loaded (no cache, or it failed
    /// to parse) to download in full instead of asking for a 304.
    @concurrent
    func sync(hasData: Bool) async throws -> MarketSyncResult {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var state = loadState()

        // Daily bars: required — any failure fails the sync.
        let barsDownload = try await download(
            MarketDataSource.dailyBars, etag: hasData ? state.barsETag : nil, cachedFile: barsFile
        )
        var bars: [String: [DailyBar]]?
        if let barsDownload {
            defer { try? FileManager.default.removeItem(at: barsDownload.file) }
            let parsed = try DailyBarsParser.parse(Data(contentsOf: barsDownload.file, options: .alwaysMapped))
            try BarsSnapshot.write(parsed.bars, to: barsFile)
            bars = parsed.bars
            state.barsETag = barsDownload.etag
            state.lastChangedAt = .now
        }

        // Names: best effort — prices are still useful without fresh names.
        var info: [String: StockInfo]?
        var namesWarning: String?
        do {
            if let namesDownload = try await download(
                MarketDataSource.names, etag: hasData ? state.namesETag : nil, cachedFile: namesFile
            ) {
                guard let parsed = StockNamesParser.parse(try Data(contentsOf: namesDownload.file)) else {
                    try? FileManager.default.removeItem(at: namesDownload.file)
                    throw MarketDataError.unreadableNames
                }
                try replace(namesFile, with: namesDownload.file)
                info = parsed
                state.namesETag = namesDownload.etag
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            namesWarning = "Company names weren't updated: \(error.localizedDescription)"
        }

        state.lastCheckedAt = .now
        try JSONEncoder().encode(state).write(to: stateFile, options: .atomic)
        return MarketSyncResult(bars: bars, info: info, namesWarning: namesWarning, state: state)
    }

    /// Stalled or dropped connections get one immediate retry: a download from raw.githubusercontent.com was seen to
    /// stall part-way and time out, then succeed on the next attempt. Offline (`notConnectedToInternet`) is not retried.
    private static let retriedErrors: Set<URLError.Code> = [.timedOut, .networkConnectionLost, .cannotConnectToHost]

    /// GETs `url` into a temporary file. Returns `nil` for 304 Not Modified. `etag` is sent only when the cached
    /// copy exists, so a missing cache always downloads.
    private func download(_ url: URL, etag: String?, cachedFile: URL) async throws -> (file: URL, etag: String?)? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        if let etag, FileManager.default.fileExists(atPath: cachedFile.path(percentEncoded: false)) {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        let file: URL
        let response: URLResponse
        do {
            (file, response) = try await session.download(for: request)
        } catch let error as URLError where Self.retriedErrors.contains(error.code) {
            (file, response) = try await session.download(for: request)
        }
        guard let http = response as? HTTPURLResponse else {
            try? FileManager.default.removeItem(at: file)
            throw MarketDataError.notHTTP
        }
        switch http.statusCode {
        case 200:
            return (file, http.value(forHTTPHeaderField: "ETag"))
        case 304:
            try? FileManager.default.removeItem(at: file)
            return nil
        default:
            try? FileManager.default.removeItem(at: file)
            throw MarketDataError.httpStatus(http.statusCode)
        }
    }

    /// Moves `source` over `destination`.
    private func replace(_ destination: URL, with source: URL) throws {
        if FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: source)
        } else {
            try FileManager.default.moveItem(at: source, to: destination)
        }
    }
}
