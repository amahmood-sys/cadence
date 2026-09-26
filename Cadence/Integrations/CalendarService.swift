import EventKit
import Foundation

/// Reads the system calendar for conflict-avoidance, and — only when a person turns on
/// calendar sync in Settings — writes scheduled tasks into a dedicated "Cadence" calendar it
/// creates for itself. It never touches a calendar it didn't create, and never reads or writes
/// anything beyond that one calendar's own events.
@Observable
final class CalendarService {
    private let store = EKEventStore()

    private(set) var authorized = false
    private(set) var events: [BusyInterval] = []
    /// Set whenever creating the Cadence calendar or writing an event fails, and cleared on the
    /// next success — a write failure here was previously swallowed silently, which is exactly
    /// the kind of thing that made it invisible that nothing was actually being synced.
    private(set) var lastWriteError: String?

    private static let writeCalendarIdentifierKey = "cadence.writeCalendarIdentifier"

    #if os(iOS)
    private static let settingsPathHint = "iOS Settings → Privacy & Security → Calendars"
    #else
    private static let settingsPathHint = "System Settings → Privacy & Security → Calendars"
    #endif

    func requestAccess() async {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .fullAccess:
            authorized = true
        case .notDetermined:
            authorized = (try? await store.requestFullAccessToEvents()) ?? false
        default:
            authorized = false
        }
        if !authorized {
            lastWriteError = "Calendar access isn't granted. Allow it for Cadence in \(Self.settingsPathHint)."
        }
    }

    func refresh(from start: Date, days: Int = 7) {
        guard authorized else {
            events = []
            return
        }

        let calendar = Calendar.current
        let from = calendar.startOfDay(for: start)
        guard let to = calendar.date(byAdding: .day, value: days, to: from) else { return }

        // Excludes Cadence's own calendar — otherwise a synced task reappears as a second,
        // duplicate "busy" block pulled back from the very event this app wrote for it.
        let readableCalendars = store.calendars(for: .event)
            .filter { $0.calendarIdentifier != writeCalendarIdentifier }

        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: readableCalendars)
        events = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.status != .canceled }
            .map { BusyInterval(start: $0.startDate, end: $0.endDate, title: $0.title ?? "Event", isCalendarEvent: true) }
    }

    private var writeCalendarIdentifier: String? {
        UserDefaults.standard.string(forKey: Self.writeCalendarIdentifierKey)
    }

    func events(on day: Date) -> [BusyInterval] {
        let calendar = Calendar.current
        return events
            .filter { calendar.isDate($0.start, inSameDayAs: day) }
            .sorted { $0.start < $1.start }
    }

    // MARK: - Writing (the dedicated "Cadence" calendar)

    /// Finds the calendar Cadence created for itself, or creates it once and remembers its
    /// identifier — kept separate from personal/work calendars so it's obvious which events
    /// came from Cadence, and removable in one step by deleting that calendar.
    private func writeCalendar() -> EKCalendar? {
        guard authorized else {
            lastWriteError = "Calendar access isn't granted. Allow it for Cadence in \(Self.settingsPathHint)."
            return nil
        }

        if let id = writeCalendarIdentifier, let existing = store.calendar(withIdentifier: id) {
            return existing
        }

        guard let source = store.defaultCalendarForNewEvents?.source
            ?? store.sources.first(where: { $0.sourceType == .local })
            ?? store.sources.first
        else {
            lastWriteError = "Couldn't find anywhere to put a new calendar — no calendar account is set up on this device."
            return nil
        }

        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = "Cadence"
        calendar.source = source

        do {
            try store.saveCalendar(calendar, commit: true)
            UserDefaults.standard.set(calendar.calendarIdentifier, forKey: Self.writeCalendarIdentifierKey)
            lastWriteError = nil
            return calendar
        } catch {
            lastWriteError = "Couldn't create the Cadence calendar: \(error.localizedDescription)"
            return nil
        }
    }

    /// Creates or updates the event mirroring this task's scheduled time. Returns the event's
    /// identifier to store on the task, or nil if there's no access, no time, or the write failed.
    @discardableResult
    func syncEvent(for task: TaskItem) -> String? {
        guard let start = task.scheduledStart, let end = task.scheduledEnd else { return nil }
        guard let calendar = writeCalendar() else { return nil }

        let event: EKEvent
        if let id = task.calendarEventID, let existing = store.event(withIdentifier: id) {
            event = existing
        } else {
            event = EKEvent(eventStore: store)
            event.calendar = calendar
        }

        event.title = task.title
        event.startDate = start
        event.endDate = end
        event.notes = task.details.isEmpty ? nil : task.details

        do {
            try store.save(event, span: .thisEvent, commit: true)
            lastWriteError = nil
            return event.eventIdentifier
        } catch {
            lastWriteError = "Couldn't save \"\(task.title)\" to the calendar: \(error.localizedDescription)"
            return nil
        }
    }

    /// Removes the event tied to this task, if one exists — used when a task's time is cleared,
    /// the task is deleted or cancelled, or calendar sync is turned off.
    func removeEvent(for task: TaskItem) {
        guard let id = task.calendarEventID, let event = store.event(withIdentifier: id) else { return }
        do {
            try store.remove(event, span: .thisEvent, commit: true)
            lastWriteError = nil
        } catch {
            lastWriteError = "Couldn't remove \"\(task.title)\" from the calendar: \(error.localizedDescription)"
        }
    }
}
