import SwiftUI
import UIKit
import CloudKit
import CoreData

/// Tasks, reflections, focus sessions, goals, habits, and preferences all sync automatically
/// through the user's private iCloud account — SwiftData's CloudKit mirroring runs in the
/// background the moment `AppContainer` opens, with no file to pick and nothing to turn on here.
/// This section is status, not controls: the same "no silent degradation" rule this app applies
/// to AI failures applies to sync failures too.
@Observable
final class CloudSyncStatus {
    enum AccountState: Equatable {
        case checking, available, noAccount, restricted, temporarilyUnavailable, unknown

        var message: String? {
            switch self {
            case .checking, .available: nil
            case .noAccount: "Sign in to iCloud to sync your tasks across devices."
            case .restricted: "iCloud is restricted on this device, so syncing is unavailable."
            case .temporarilyUnavailable: "iCloud is temporarily unavailable — Cadence will keep trying."
            case .unknown: "Couldn't check iCloud account status."
            }
        }
    }

    private(set) var accountState: AccountState = .checking
    private(set) var lastSyncedAt: Date?
    private(set) var lastError: String?
    private(set) var isSyncing = false

    private let container = CKContainer.default()
    private var observer: NSObjectProtocol?

    init() {
        refreshAccountStatus()
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil, queue: .main
        ) { [weak self] note in self?.handle(note) }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func refreshAccountStatus() {
        Task { @MainActor in
            guard let status = try? await container.accountStatus() else {
                accountState = .unknown
                return
            }
            accountState = Self.map(status)
        }
    }

    private func handle(_ note: Notification) {
        guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
            as? NSPersistentCloudKitContainer.Event else { return }
        isSyncing = event.endDate == nil
        if let error = event.error {
            lastError = error.localizedDescription
        } else if event.endDate != nil {
            lastError = nil
            lastSyncedAt = event.endDate
        }
    }

    private static func map(_ status: CKAccountStatus) -> AccountState {
        switch status {
        case .available: .available
        case .noAccount: .noAccount
        case .restricted: .restricted
        case .temporarilyUnavailable: .temporarilyUnavailable
        default: .unknown
        }
    }
}

struct CloudSyncSection: View {
    @State private var status = CloudSyncStatus()

    var body: some View {
        Section {
            switch status.accountState {
            case .checking:
                Label("Checking iCloud status…", systemImage: "icloud")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .available:
                Label("iCloud sync is on", systemImage: "checkmark.icloud.fill")
                if let last = status.lastSyncedAt {
                    Text("Last synced \(last.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if status.isSyncing {
                    HStack {
                        Text("Syncing…")
                        Spacer()
                        ProgressView().controlSize(.small)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            default:
                if let message = status.accountState.message {
                    Label(message, systemImage: "exclamationmark.icloud")
                    if status.accountState == .noAccount {
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                }
            }

            if let error = status.lastError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Sync")
        } footer: {
            Text("""
            Cadence keeps your tasks, reflections, focus sessions, goals, and habits synced \
            automatically through your private iCloud account. Nothing to set up — just stay \
            signed into iCloud on each device.
            """)
        }
        .onAppear { status.refreshAccountStatus() }
    }
}
