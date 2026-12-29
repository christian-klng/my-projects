import SwiftUI

/// Shows how the sync is doing. A click syncs now, or opens the settings if there is no database yet.
struct SyncButton: View {
    @Environment(\.openSettings) private var openSettings
    let sync: SyncController

    var body: some View {
        Button(sync.label, systemImage: sync.symbol) {
            if sync.state == .notConfigured { openSettings() } else { sync.syncNow() }
        }
        .contentTransition(.symbolEffect(.replace))
        .symbolEffect(.pulse, isActive: sync.isSyncing)
        .help(sync.label)
    }
}

extension SyncController {
    var symbol: String {
        if isSyncing { return "arrow.trianglehead.2.clockwise.rotate.90.icloud" }
        return switch state {
        case .notConfigured: "externaldrive.badge.plus"
        case .waiting: "icloud"
        case .synced: "checkmark.icloud"
        case .offline: "icloud.slash"
        case .failed: "exclamationmark.icloud"
        }
    }

    var label: String {
        if isSyncing { return "Syncing" }
        return switch state {
        case .notConfigured: "Connect Database"
        case .waiting: "Waiting"
        case .synced(let date): "Synced at \(date.formatted(date: .omitted, time: .shortened))"
        case .offline: "Offline. Changes are saved on this Mac."
        case .failed(let message): message
        }
    }
}
