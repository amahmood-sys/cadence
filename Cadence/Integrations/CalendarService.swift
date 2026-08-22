import EventKit
import Foundation

/// Read-only view of the system calendar. Cadence treats events as unavailable time and
/// never writes to EventKit — there is deliberately no save or remove path here.
@Observable
final class CalendarService {
    private let store = EKEventStore()

    private(set) var authorized = false
    private(set) var events: [BusyInterval] = []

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
    }

    func refresh(from start: Date, days: Int = 7) {
        guard authorized else {
            events = []
            return
        }

        let calendar = Calendar.current
        let from = calendar.startOfDay(for: start)
        guard let to = calendar.date(byAdding: .day, value: days, to: from) else { return }

        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: nil)
        events = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.status != .canceled }
            .map { BusyInterval(start: $0.startDate, end: $0.endDate, title: $0.title ?? "Event", isCalendarEvent: true) }
    }

    func events(on day: Date) -> [BusyInterval] {
        let calendar = Calendar.current
        return events
            .filter { calendar.isDate($0.start, inSameDayAs: day) }
            .sorted { $0.start < $1.start }
    }
}
