import Foundation

/// App Group prepared for a future Share Extension (decision D10).
///
/// No entitlement exists yet, and the SwiftData store deliberately stays in the app sandbox
/// (`groupContainer: .none` in `ModelContainerFactory`).
nonisolated enum AppGroup {
    static let identifier = "group.com.ifahimkhan.candlesticklens"

    /// Whether the system returns a container URL for `identifier`.
    static var isContainerReachable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) != nil
    }
}
