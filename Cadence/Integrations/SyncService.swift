import Foundation
import SwiftData
import SwiftUI

/// The whole database, flattened for transport.
struct SyncPayload: Codable {
    struct TaskRecord: Codable {
        var id: UUID
        var title: String
        var details: String
        var createdAt: Date
        var updatedAt: Date
        var scheduledStart: Date?
        var scheduledEnd: Date?
        var dueDate: Date?
        var estimatedMinutes: Int
        /// Optional so files written before durations could be omitted still decode; absent
        /// means the task carries one, which is what those files meant.
        var hasEstimate: Bool?
        var actualMinutes: Int
        var importance: Int
        var status: String
        var category: String
        var completedAt: Date?
        var startedAt: Date?
        var postponedCount: Int
    }

    struct ReflectionRecord: Codable {
        var id: UUID
        var date: Date
        var createdAt: Date
        var updatedAt: Date
        var kind: String
        var sleepQuality: String
        var focusAreas: [String]
        var plannedWork: String
        var accomplishments: String
        var difficulties: String
        var feelings: String
        var improvements: String
        var snapshot: String
        var wentWell: String
        var learned: String
        var tomorrow: String
        var analysisGeneratedAt: Date?
        var analysisWasLocal: Bool
    }

    var formatVersion = 1
    var generatedAt: Date
    var deviceName: String
    var tasks: [TaskRecord]
    var reflections: [ReflectionRecord]

    static func emptyFileContents() -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let empty = SyncPayload(
            generatedAt: Date(),
            deviceName: UIDevice.current.name,
            tasks: [],
            reflections: []
        )
        return (try? encoder.encode(empty)) ?? Data("{}".utf8)
    }
}

@Observable
final class SyncService {
    enum Status: Equatable {
        case notConfigured
        case idle(lastSynced: Date?)
        case working
        case failed(String)
    }

    private static let bookmarkKey = "cadence.sync.bookmark"
    private static let lastSyncedKey = "cadence.sync.lastSynced"

    private(set) var status: Status = .notConfigured
    private(set) var fileName: String?

    init() { refreshStatus() }

    var isConfigured: Bool { UserDefaults.standard.data(forKey: Self.bookmarkKey) != nil }

    /// Stores a bookmark to the user-chosen file, not a path. The sandbox only grants access
    /// to what the picker handed us, and that access has to survive relaunch.
    func adopt(url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? url.bookmarkData(options: .minimalBookmark) else {
            status = .failed("That file could not be opened.")
            return
        }
        UserDefaults.standard.set(data, forKey: Self.bookmarkKey)
        fileName = url.lastPathComponent
        refreshStatus()
    }

    func forget() {
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        UserDefaults.standard.removeObject(forKey: Self.lastSyncedKey)
        fileName = nil
        status = .notConfigured
    }

    /// Read the shared file, merge it in, then write the merged result back, so both devices
    /// end up with the union of their changes instead of one clobbering the other.
    @discardableResult
    func sync(context: ModelContext) -> Bool {
        guard let url = resolveURL() else {
            status = .notConfigured
            return false
        }

        status = .working
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        // A writing-only coordination does not guarantee iCloud has already pulled the other
        // device's latest upload down to this one — so a plain read through it can silently
        // return stale local content. That produced exactly the failure mode this fixes: each
        // device "succeeds" at sync, but a merge against a stale read clobbers the other
        // device's change instead of keeping it. Nudging a download first, then pairing a
        // reading intent with the writing one, is the documented fix for read-modify-write on
        // an iCloud Drive file.
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)

        var coordinationError: NSError?
        var success = false
        NSFileCoordinator().coordinate(
            readingItemAt: url, options: [],
            writingItemAt: url, options: .forMerging,
            error: &coordinationError
        ) { readURL, writeURL in
            if let data = try? Data(contentsOf: readURL), !data.isEmpty {
                if let remote = try? Self.decoder.decode(SyncPayload.self, from: data) {
                    merge(remote, into: context)
                } else if !Self.isBlank(data) {
                    // Only refuse files with real content that is not ours — a brand new or
                    // placeholder file should just be filled in, not rejected.
                    status = .failed("That file is not a Cadence sync file.")
                    return
                }
            }

            guard let outgoing = try? Self.encoder.encode(snapshot(from: context)) else {
                status = .failed("Could not package your data.")
                return
            }
            do {
                try outgoing.write(to: writeURL, options: .atomic)
                success = true
            } catch {
                status = .failed(error.localizedDescription)
            }
        }

        if let coordinationError {
            status = .failed(coordinationError.localizedDescription)
            return false
        }
        guard success else { return false }

        let now = Date()
        UserDefaults.standard.set(now, forKey: Self.lastSyncedKey)
        status = .idle(lastSynced: now)
        return true
    }

    // MARK: - Merge

    /// Last edit wins, per record. Deletions do not propagate — without tombstones there is no
    /// way to tell "deleted on the other device" from "not created here yet", and silently
    /// losing a task is far worse than an extra one reappearing.
    private func merge(_ remote: SyncPayload, into context: ModelContext) {
        let localTasks = (try? context.fetch(FetchDescriptor<TaskItem>())) ?? []
        var tasksByID = Dictionary(localTasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        for record in remote.tasks {
            if let existing = tasksByID[record.id] {
                guard record.updatedAt > existing.updatedAt else { continue }
                apply(record, to: existing)
            } else {
                let task = TaskItem(title: record.title)
                task.id = record.id
                apply(record, to: task)
                context.insert(task)
                tasksByID[record.id] = task
            }
        }

        let localReflections = (try? context.fetch(FetchDescriptor<Reflection>())) ?? []
        var reflectionsByID = Dictionary(localReflections.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        for record in remote.reflections {
            if let existing = reflectionsByID[record.id] {
                guard record.updatedAt > existing.updatedAt else { continue }
                apply(record, to: existing)
            } else {
                let reflection = Reflection()
                reflection.id = record.id
                apply(record, to: reflection)
                context.insert(reflection)
                reflectionsByID[record.id] = reflection
            }
        }

        try? context.save()
    }

    private func apply(_ record: SyncPayload.TaskRecord, to task: TaskItem) {
        task.title = record.title
        task.details = record.details
        task.createdAt = record.createdAt
        task.updatedAt = record.updatedAt
        task.scheduledStart = record.scheduledStart
        task.scheduledEnd = record.scheduledEnd
        task.dueDate = record.dueDate
        task.estimatedMinutes = record.estimatedMinutes
        task.hasEstimate = record.hasEstimate ?? true
        task.actualMinutes = record.actualMinutes
        task.importanceRaw = record.importance
        task.statusRaw = record.status
        task.categoryRaw = record.category
        task.completedAt = record.completedAt
        task.startedAt = record.startedAt
        task.postponedCount = record.postponedCount
    }

    private func apply(_ record: SyncPayload.ReflectionRecord, to reflection: Reflection) {
        reflection.date = record.date
        reflection.createdAt = record.createdAt
        reflection.updatedAt = record.updatedAt
        reflection.kindRaw = record.kind
        reflection.sleepQuality = record.sleepQuality
        reflection.focusAreas = record.focusAreas
        reflection.plannedWork = record.plannedWork
        reflection.accomplishments = record.accomplishments
        reflection.difficulties = record.difficulties
        reflection.feelings = record.feelings
        reflection.improvements = record.improvements
        reflection.snapshotText = record.snapshot
        reflection.wentWellText = record.wentWell
        reflection.learnedText = record.learned
        reflection.tomorrowText = record.tomorrow
        reflection.analysisGeneratedAt = record.analysisGeneratedAt
        reflection.analysisWasLocal = record.analysisWasLocal
    }

    private func snapshot(from context: ModelContext) -> SyncPayload {
        let tasks = (try? context.fetch(FetchDescriptor<TaskItem>())) ?? []
        let reflections = (try? context.fetch(FetchDescriptor<Reflection>())) ?? []

        return SyncPayload(
            generatedAt: Date(),
            deviceName: UIDevice.current.name,
            tasks: tasks.map {
                .init(
                    id: $0.id, title: $0.title, details: $0.details,
                    createdAt: $0.createdAt, updatedAt: $0.updatedAt,
                    scheduledStart: $0.scheduledStart, scheduledEnd: $0.scheduledEnd,
                    dueDate: $0.dueDate, estimatedMinutes: $0.estimatedMinutes,
                    hasEstimate: $0.hasEstimate,
                    actualMinutes: $0.actualMinutes, importance: $0.importanceRaw,
                    status: $0.statusRaw, category: $0.categoryRaw,
                    completedAt: $0.completedAt, startedAt: $0.startedAt,
                    postponedCount: $0.postponedCount
                )
            },
            reflections: reflections.map {
                .init(
                    id: $0.id, date: $0.date, createdAt: $0.createdAt, updatedAt: $0.updatedAt,
                    kind: $0.kindRaw, sleepQuality: $0.sleepQuality, focusAreas: $0.focusAreas,
                    plannedWork: $0.plannedWork, accomplishments: $0.accomplishments,
                    difficulties: $0.difficulties, feelings: $0.feelings,
                    improvements: $0.improvements, snapshot: $0.snapshotText,
                    wentWell: $0.wentWellText, learned: $0.learnedText, tomorrow: $0.tomorrowText,
                    analysisGeneratedAt: $0.analysisGeneratedAt, analysisWasLocal: $0.analysisWasLocal
                )
            }
        )
    }

    // MARK: - Plumbing

    private func resolveURL() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else { return nil }
        if stale, let fresh = try? url.bookmarkData(options: .minimalBookmark) {
            UserDefaults.standard.set(fresh, forKey: Self.bookmarkKey)
        }
        return url
    }

    private func refreshStatus() {
        guard isConfigured else {
            status = .notConfigured
            return
        }
        fileName = resolveURL()?.lastPathComponent
        status = .idle(lastSynced: UserDefaults.standard.object(forKey: Self.lastSyncedKey) as? Date)
    }

    /// True for an empty file or a bare `{}` — i.e. something we can safely take over.
    private static func isBlank(_ data: Data) -> Bool {
        guard let text = String(data: data, encoding: .utf8) else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "{}"
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
