import AppKit
import Core
import Network

/// Decides when to sync: right after a change, every 30 seconds, when the app becomes active and
/// when the network changes. After failures it waits longer and longer.
@Observable
final class SyncController {
    enum State: Equatable {
        case notConfigured
        case waiting
        case synced(Date)
        /// The database cannot be reached. Changes wait on this Mac.
        case offline
        case failed(String)
    }

    private(set) var state = State.notConfigured
    /// Whether a sync is running that the user should see. The regular checks stay invisible.
    private(set) var isSyncing = false
    private(set) var settings = DatabaseSettings()

    private let store: LocalStore
    private var synchronizer: Synchronizer?
    private var timer: Task<Void, Never>?
    private var isRunning = false
    private var isRequestedAgain = false
    private var failures = 0

    private static let settingsKey = "databaseSettings"
    private static let account = "database"

    init(store: LocalStore) {
        self.store = store
        guard let data = UserDefaults.standard.data(forKey: Self.settingsKey),
              let settings = try? JSONDecoder().decode(DatabaseSettings.self, from: data)
        else { return }
        self.settings = settings
    }

    /// Watches for reasons to sync until the task is canceled.
    func run() async {
        if settings.isComplete {
            do {
                use(settings, password: try Keychain.password(for: Self.account) ?? "")
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
        async let changes: Void = watchChanges()
        async let network: Void = watchNetwork()
        async let activation: Void = watchActivation()
        _ = await (changes, network, activation)
    }

    /// Saves the connection and uses it from now on.
    func connect(_ settings: DatabaseSettings, password: String) throws {
        try Keychain.setPassword(password, for: Self.account)
        UserDefaults.standard.set(try JSONEncoder().encode(settings), forKey: Self.settingsKey)
        self.settings = settings
        use(settings, password: password)
    }

    /// Forgets the connection. The projects stay on this Mac and in the database.
    func disconnect() throws {
        try Keychain.setPassword(nil, for: Self.account)
        UserDefaults.standard.removeObject(forKey: Self.settingsKey)
        settings = DatabaseSettings()
        synchronizer = nil
        timer?.cancel()
        state = .notConfigured
    }

    func savedPassword() -> String {
        (try? Keychain.password(for: Self.account)) ?? ""
    }

    func syncNow() {
        failures = 0
        schedule(after: .zero, isVisible: true)
    }

    private func use(_ settings: DatabaseSettings, password: String) {
        synchronizer = Synchronizer(store: store, settings: settings, password: password)
        state = .waiting
        syncNow()
    }

    // MARK: Triggers

    private func watchChanges() async {
        do {
            for try await change in store.pendingChanges() where change != nil && failures == 0 {
                // Typing causes several changes in a row.
                schedule(after: .milliseconds(500), isVisible: true)
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func watchNetwork() async {
        for await path in NWPathMonitor() where path.status == .satisfied { syncNow() }
    }

    private func watchActivation() async {
        for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
            syncNow()
        }
    }

    private func schedule(after delay: Duration, isVisible: Bool) {
        guard synchronizer != nil else { return }
        timer?.cancel()
        timer = Task {
            guard (try? await Task.sleep(for: delay)) != nil else { return }
            // A separate task, because the next schedule cancels this one.
            Task { await sync(isVisible: isVisible) }
        }
    }

    // MARK: Sync

    private func sync(isVisible: Bool) async {
        guard let synchronizer else { return }
        guard !isRunning else {
            isRequestedAgain = true
            return
        }
        isRunning = true
        isSyncing = isVisible
        let result = await Swift.Result { try await synchronizer.sync() }
        isRunning = false
        isSyncing = false

        let isOutdated = self.synchronizer == nil || isRequestedAgain
        isRequestedAgain = false
        guard self.synchronizer != nil else { return }
        switch result {
        case .success:
            failures = 0
            state = .synced(.now)
        case .failure(let error):
            failures += 1
            state = error as? SyncFailure == .unreachable ? .offline : .failed(error.localizedDescription)
        }
        if isOutdated {
            schedule(after: .milliseconds(500), isVisible: true)
        } else {
            schedule(after: failures == 0 ? .seconds(30) : Synchronizer.retryDelay(afterFailures: failures), isVisible: false)
        }
    }
}

private extension Swift.Result where Failure == any Error {
    init(_ body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}
