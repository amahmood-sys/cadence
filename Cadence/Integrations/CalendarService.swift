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
    /// The "Show calendar events" switch in Settings. Off means the calendar is invisible to the
    /// app entirely — nothing drawn on the day, nothing avoided when scheduling.
    var isEnabled = true
    private var loadedEvents: [BusyInterval] = []
    /// Empty whenever the "Show calendar events" switch is off, regardless of what was loaded
    /// earlier — gating the read itself means no screen can forget to check the setting.
    var events: [BusyInterval] { isEnabled ? loadedEvents : [] }
    /// Set whenever creating the Cadence calendar or writing an event fails, and cleared on the
    /// next success — a write failure here was previously swallowed silently, which is exactly
    /// the kind of thing that made it invisible that nothing was actually being synced.
    private(set) var lastWriteError: String?

    private static let writeCalendarIdentifierKey = "cadence.writeCalendarIdentifier"
    private static let doneEventsKey = "cadence.doneCalendarEvents"
    private static let hiddenEventsKey = "cadence.hiddenCalendarEvents"

    /// Calendar events can't be completed or deleted from here — they belong to the Calendar app
    /// — so "done" and "hidden" are remembered locally, per event occurrence.
    private(set) var doneEventKeys = Set(UserDefaults.standard.stringArray(forKey: CalendarService.doneEventsKey) ?? [])
    private(set) var hiddenEventKeys = Set(UserDefaults.standard.stringArray(forKey: CalendarService.hiddenEventsKey) ?? [])

    func isDone(_ event: BusyInterval) -> Bool {
        event.key.map(doneEventKeys.contains) ?? false
    }

    func toggleDone(_ event: BusyInterval) {
        guard let key = event.key else { return }
        if doneEventKeys.contains(key) { doneEventKeys.remove(key) } else { doneEventKeys.insert(key) }
        UserDefaults.standard.set(Array(doneEventKeys), forKey: Self.doneEventsKey)
    }

    /// Takes the event out of the day and out of scheduling — hiding something and then still
    /// having new tasks planned around it would make no sense.
    func hide(_ event: BusyInterval) {
        guard let key = event.key else { return }
        hiddenEventKeys.insert(key)
        UserDefaults.standard.set(Array(hiddenEventKeys), forKey: Self.hiddenEventsKey)
        loadedEvents.removeAll { $0.key == key }
    }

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

    /// Three weeks, so "next friday" said on a Monday still has its busy times.
    /// shortcut: further-out days are scheduled blind, widen if people plan months ahead.
    func refresh(from start: Date, days: Int = 21) {
        guard authorized, isEnabled else {
            loadedEvents = []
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
        loadedEvents = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.status != .canceled }
            .map { event in
                let key = "\(event.eventIdentifier ?? event.title ?? "")|\(Int(event.startDate.timeIntervalSince1970))"
                return BusyInterval(start: event.startDate, end: event.endDate, title: event.title ?? "Event", isCalendarEvent: true, key: key)
            }
            .filter { !hiddenEventKeys.contains($0.key ?? "") }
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

    // MARK: - Reminders (read-only import)

    /// An open Apple Reminder, copied out of EventKit so it can cross back to the main actor.
    struct OpenReminder: Identifiable, Hashable {
        let id: String
        let title: String
        let notes: String
        let due: Date?
        let listName: String
    }

    /// Asked for only when the person opens the import sheet, never at launch — most people
    /// will never use it, and an unexplained Reminders prompt reads as overreach.
    /// Throws with a sentence the sheet can show as-is.
    func openReminders() async throws -> [OpenReminder] {
        var granted = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        if EKEventStore.authorizationStatus(for: .reminder) == .notDetermined {
            granted = (try? await store.requestFullAccessToReminders()) ?? false
        }
        guard granted else { throw ReminderAccessError() }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                let open = (reminders ?? []).compactMap { reminder -> OpenReminder? in
                    let title = (reminder.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    // A shared list never upgraded to new Reminders holds only iOS's own
                    // placeholder rows ("Where are my reminders?"); iOS marks its name with ⚠️.
                    // shortcut: matched on that marker, as EventKit exposes no flag for it.
                    guard !title.isEmpty, reminder.calendar?.title.unicodeScalars.contains("\u{26A0}") != true else { return nil }
                    return OpenReminder(
                        id: reminder.calendarItemExternalIdentifier ?? reminder.calendarItemIdentifier,
                        title: title,
                        notes: reminder.notes ?? "",
                        // `.date` on bare components is nil unless they carry a calendar.
                        due: reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                        listName: reminder.calendar?.title ?? ""
                    )
                }
                continuation.resume(returning: open.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) })
            }
        }
    }

    struct ReminderAccessError: LocalizedError {
        var errorDescription: String? {
            "Cadence can't see your reminders. Allow it in \(CalendarService.remindersPathHint)."
        }
    }

    #if os(iOS)
    fileprivate static let remindersPathHint = "iOS Settings → Privacy & Security → Reminders"
    #else
    fileprivate static let remindersPathHint = "System Settings → Privacy & Security → Reminders"
    #endif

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
        // Calendar identifiers are per device, but the calendar itself syncs: a second device
        // must adopt the one the first created, not add another "Cadence" beside it.
        if let existing = store.calendars(for: .event).first(where: { $0.title == "Cadence" && $0.allowsContentModifications }) {
            UserDefaults.standard.set(existing.calendarIdentifier, forKey: Self.writeCalendarIdentifierKey)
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
        if let existing = existingEvent(for: task) {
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
            // The external identifier is the same on every device; `eventIdentifier` is not,
            // and the task's stored ID travels to other devices through iCloud.
            return event.calendarItemExternalIdentifier ?? event.eventIdentifier
        } catch {
            lastWriteError = "Couldn't save \"\(task.title)\" to the calendar: \(error.localizedDescription)"
            return nil
        }
    }

    /// Removes the event tied to this task, if one exists — used when a task's time is cleared,
    /// the task is deleted or cancelled, or calendar sync is turned off.
    /// False when the event couldn't be found here (another device's, not synced yet) or
    /// couldn't be removed — the caller should then keep the task's ID rather than orphan it.
    @discardableResult
    func removeEvent(for task: TaskItem) -> Bool {
        guard let event = existingEvent(for: task) else { return false }
        do {
            try store.remove(event, span: .thisEvent, commit: true)
            lastWriteError = nil
            return true
        } catch {
            lastWriteError = "Couldn't remove \"\(task.title)\" from the calendar: \(error.localizedDescription)"
            return false
        }
    }

    /// Old IDs are device-local `eventIdentifier`s; newer ones are external identifiers.
    private func existingEvent(for task: TaskItem) -> EKEvent? {
        guard let id = task.calendarEventID else { return nil }
        return store.event(withIdentifier: id)
            ?? store.calendarItems(withExternalIdentifier: id).compactMap { $0 as? EKEvent }.first
    }
}
