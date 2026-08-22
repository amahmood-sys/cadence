import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Sync via a file the user picks — typically in iCloud Drive, so Apple syncs the file and
/// Cadence only has to merge it. Chosen because CloudKit needs a paid developer account.
struct SyncSection: View {
    @Environment(\.modelContext) private var context
    /// Passed in instead of read from the environment. Sheet content does not reliably
    /// inherit it, and a non-optional lookup that misses is a hard crash.
    let sync: SyncService

    @State private var showPicker = false
    @State private var showCreate = false
    @State private var message: String?

    var body: some View {
        Section {
            if sync.isConfigured {
                HStack {
                    Label(sync.fileName ?? "Sync file", systemImage: "doc")
                        .lineLimit(1)
                    Spacer()
                    Button("Change") { showPicker = true }
                        .font(.footnote)
                }

                Button {
                    runSync()
                } label: {
                    HStack {
                        Text("Sync now")
                        Spacer()
                        if case .working = sync.status {
                            ProgressView().controlSize(.small)
                        }
                    }
                }

                Button("Stop syncing", role: .destructive) { sync.forget() }
            } else {
                Button("Create a sync file") { showCreate = true }
                Button("Use an existing sync file") { showPicker = true }
            }

            statusLine
        } header: {
            Text("Sync")
        } footer: {
            Text("""
            Pick a file in iCloud Drive and Cadence keeps it up to date. Open the same file on \
            your other device to share tasks and reflections between them.

            Apple syncs the file; Cadence merges it, most recent edit winning per item. Deleting \
            something on one device does not delete it on the other.
            """)
        }
        .fileImporter(
            isPresented: $showPicker,
            // .data as a fallback, not just .json: a file synced from another device can
            // report its type inconsistently until iCloud fully settles it, and a strict
            // .json filter then greys the file out in the picker as "doesn't match" even
            // though it opens fine. The JSON decode step still validates real content.
            allowedContentTypes: [.json, .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                sync.adopt(url: url)
                runSync()
            case .failure(let error):
                message = error.localizedDescription
            }
        }
        .fileExporter(
            isPresented: $showCreate,
            document: EmptySyncDocument(),
            contentType: .json,
            defaultFilename: "Cadence Sync"
        ) { result in
            switch result {
            case .success(let url):
                sync.adopt(url: url)
                runSync()
            case .failure(let error):
                message = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        switch sync.status {
        case .idle(let last):
            if let last {
                Text("Last synced \(last.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .failed(let reason):
            Label(reason, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.secondary)
        default:
            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func runSync() {
        message = nil
        sync.sync(context: context)
        WidgetBridge.refresh(context: context)
    }
}

/// Seeds a new sync file with a valid empty payload, not a bare `{}` — the decoder would
/// reject that as "not a Cadence sync file" on the very first sync.
struct EmptySyncDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    // Declared explicitly: without this, FileDocument falls back to a generic type when
    // writing, which is why Files reported the exported file as "Data" instead of "JSON".
    static var writableContentTypes: [UTType] { [.json] }

    init() {}
    init(configuration: ReadConfiguration) throws {}

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: SyncPayload.emptyFileContents())
    }
}
