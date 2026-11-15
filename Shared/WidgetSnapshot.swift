import Foundation

/// The slice of state the widget needs, written by the app and read by the extension.
///
/// This is a plain JSON file, not a shared SwiftData store — the widget gets a
/// few seconds and a tight memory budget, and standing up the full model container there is
/// both slow and a common source of widget crashes. This keeps the extension trivial.
struct WidgetSnapshot: Codable {
    struct Entry: Codable, Identifiable {
        var id: UUID
        var title: String
        /// Nil when nothing has been booked yet. Having no time is not the same as having
        /// nothing to do, so these still belong on today's list.
        var start: Date?
        var end: Date?
        var category: String
        var isCompleted: Bool
    }

    var generatedAt: Date
    var entries: [Entry]
    var completedToday: Int
    var plannedToday: Int
    var remainingMinutes: Int
    /// The same view of each following day, as of its midnight. Nil in files from older builds.
    var nextDays: [WidgetSnapshot]? = nil

    /// The day the widget is actually showing: the latest one that has begun.
    func current(at date: Date) -> WidgetSnapshot {
        ([self] + (nextDays ?? [])).last { $0.generatedAt <= date } ?? self
    }

    static let empty = WidgetSnapshot(
        generatedAt: .distantPast,
        entries: [],
        completedToday: 0,
        plannedToday: 0,
        remainingMinutes: 0
    )

    /// Everything still on the plate, oldest slot first.
    ///
    /// Deliberately not filtered by time: a task whose slot has passed has not been dealt
    /// with, it is just late. Hiding it here read as "done" and quietly lost work.
    var unfinished: [Entry] {
        entries.filter { !$0.isCompleted }
    }
}

enum WidgetSnapshotStore {
    static let appGroupID = "group.com.aayanmahmood.cadence"
    private static let filename = "widget-snapshot.json"

    /// Under `Library/`, not the container root — that is where Apple expects app-group
    /// data to live, and files at the root are not readable by the debugging tools.
    static var url: URL? {
        guard let container = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
        else { return nil }

        let library = container.appending(path: "Library")
        try? FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        return library.appending(path: filename)
    }

    static func write(_ snapshot: WidgetSnapshot) {
        guard let url else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func read() -> WidgetSnapshot {
        guard let url, let data = try? Data(contentsOf: url) else { return .empty }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(WidgetSnapshot.self, from: data)) ?? .empty
    }
}
