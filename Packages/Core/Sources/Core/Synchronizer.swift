/// Brings this Mac and the shared database to the same state.
public struct Synchronizer: Sendable {
    let store: LocalStore
    let shared: SharedDatabase

    public init(store: LocalStore, settings: DatabaseSettings, password: String) {
        self.store = store
        shared = SharedDatabase(settings: settings, password: password)
    }

    public func sync() async throws {
        let (sent, received) = try await shared.exchange { try store.outgoing(to: $0, at: $1) }
        try store.apply(received, confirming: sent)
    }

    /// How long to wait after a number of failures in a row: 5 seconds at first, 5 minutes at most.
    public static func retryDelay(afterFailures count: Int) -> Duration {
        .seconds(min(5 * (1 << min(max(count - 1, 0), 6)), 300))
    }
}
