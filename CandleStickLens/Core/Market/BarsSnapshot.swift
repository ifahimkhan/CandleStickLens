import Foundation

/// Parsed daily bars saved in a compact binary form, so a launch reads them back in milliseconds instead of
/// re-parsing the 27 MB CSV (about 6 s in a Debug build on the simulator).
///
/// Each symbol's bars are stored as raw `DailyBar` memory inside a binary property list. `version` and `stride`
/// guard against a layout change in a later build: a mismatch reads as "no cache" and the next sync downloads in
/// full. Only ever read by the build that wrote it on the same device, so byte order is not an issue.
nonisolated struct BarsSnapshot: Codable {
    static let currentVersion = 1

    var version: Int
    var stride: Int
    var bars: [String: Data]

    init(_ bars: [String: [DailyBar]]) {
        version = Self.currentVersion
        stride = MemoryLayout<DailyBar>.stride
        self.bars = bars.mapValues { series in series.withUnsafeBytes { Data($0) } }
    }

    /// The bars, or `nil` when the snapshot was written by an incompatible build or is damaged.
    func decoded() -> [String: [DailyBar]]? {
        guard version == Self.currentVersion, stride == MemoryLayout<DailyBar>.stride else { return nil }
        var result: [String: [DailyBar]] = [:]
        result.reserveCapacity(bars.count)
        for (symbol, data) in bars {
            let count = data.count / stride
            guard data.count == count * stride else { return nil }
            result[symbol] = [DailyBar](unsafeUninitializedCapacity: count) { buffer, initialized in
                data.withUnsafeBytes { UnsafeMutableRawBufferPointer(buffer).copyMemory(from: $0) }
                initialized = count
            }
        }
        return result
    }

    static func write(_ bars: [String: [DailyBar]], to url: URL) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(BarsSnapshot(bars)).write(to: url, options: .atomic)
    }

    /// `nil` when the file is missing, unreadable or from an incompatible build.
    static func read(from url: URL) -> [String: [DailyBar]]? {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped),
              let snapshot = try? PropertyListDecoder().decode(BarsSnapshot.self, from: data)
        else { return nil }
        return snapshot.decoded()
    }
}
