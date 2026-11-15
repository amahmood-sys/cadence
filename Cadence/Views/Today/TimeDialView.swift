import SwiftUI
import SwiftData

/// 24-hour dial for one day: midnight at the top, running clockwise. Lives on Schedule, where
/// planning happens — Day only shows what's next. Solid arcs are finished work, faded arcs are
/// what's still booked; whatever's left of the track reads as free without needing its own color.
struct TimeDialView: View {
    @Query private var tasks: [TaskItem]
    @Query private var preferenceRecords: [Preferences]
    @Environment(CalendarService.self) private var calendarService
    let day: Date
    let calendar: Calendar

    private var preferences: Preferences { preferenceRecords.first ?? Preferences() }

    var body: some View {
        // Filtered once per render and threaded through; the arcs, legend and center text all
        // start from the same list.
        let dayTasks = dayTasks
        let done = doneMinutes(dayTasks)
        let booked = bookedMinutes(dayTasks)

        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color(.secondarySystemFill), lineWidth: 16)

                ForEach(taskSegments(dayTasks)) { segment in
                    ArcSlice(start: segment.start, length: segment.length, color: segment.color, lineWidth: 16)
                }

                if calendar.isDateInToday(day) { nowDot }

                VStack(spacing: 2) {
                    Text(Format.duration(minutes: freeMinutes(dayTasks)))
                        .font(.title2)
                        .fontWeight(.bold)
                    Text("free")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                hourLabel("12A", angle: 0)
                hourLabel("6A", angle: 90)
                hourLabel("12P", angle: 180)
                hourLabel("6P", angle: 270)
            }
            .frame(width: 210, height: 210)
            .padding(24)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(Format.duration(minutes: freeMinutes(dayTasks))) free, \(Format.duration(minutes: done)) done, \(Format.duration(minutes: booked)) booked")

            HStack(spacing: 20) {
                legend("\(Format.duration(minutes: done)) done", opacity: 1)
                legend("\(Format.duration(minutes: booked)) booked", opacity: 0.4)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func legend(_ text: String, opacity: Double) -> some View {
        HStack(spacing: 6) {
            Circle().fill(Theme.accent.opacity(opacity)).frame(width: 10, height: 10)
            Text(text)
        }
    }

    private func hourLabel(_ text: String, angle: Double) -> some View {
        let radians = angle * .pi / 180
        return Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .offset(x: sin(radians) * 124, y: -cos(radians) * 124)
    }

    private var nowDot: some View {
        let radians = dayFraction(of: Date()) * 2 * .pi
        return Circle()
            .fill(Color.primary)
            .overlay(Circle().stroke(Theme.canvas, lineWidth: 3))
            .frame(width: 14, height: 14)
            .offset(x: sin(radians) * 97, y: -cos(radians) * 97)
    }

    private func dayFraction(of date: Date) -> Double {
        let minutes = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return Double(minutes) / 1440
    }

    // MARK: - Calculations

    private var dayTasks: [TaskItem] {
        tasks.filter { task in
            guard task.status != .cancelled else { return false }
            if let start = task.scheduledStart, calendar.isDate(start, inSameDayAs: day) { return true }
            // A carried-over task keeps its original scheduledStart even once completed today;
            // without this, finishing it made it vanish from today's totals.
            return task.status == .completed && calendar.isDate(task.completedAt ?? .distantPast, inSameDayAs: day)
        }
    }

    /// Actual tracked time only — never the estimate. A task completed without ever being
    /// timed has `actualMinutes == 0` and should read as 0 done, not as however long it was
    /// guessed to take.
    private func doneMinutes(_ dayTasks: [TaskItem]) -> Int {
        dayTasks.filter { $0.status == .completed }.reduce(0) { $0 + $1.actualMinutes }
    }

    private func bookedMinutes(_ dayTasks: [TaskItem]) -> Int {
        dayTasks
            .filter { $0.status != .completed && $0.status != .cancelled && $0.scheduledStart != nil }
            .reduce(0) { $0 + ($1.estimate ?? 0) }
    }

    /// What's left of the working day after what's already booked — not the 24 hours on the
    /// dial, which would always read as nearly all free.
    /// Calendar events count as taken, and only what still lies ahead of now — a booking
    /// that already passed doesn't eat into the time that's left. Overlaps count once.
    private func freeMinutes(_ dayTasks: [TaskItem]) -> Int {
        func at(_ parts: DateComponents) -> Date {
            calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
        }
        let end = at(preferences.workdayEnd)
        var from = at(preferences.workdayStart)
        if calendar.isDateInToday(day) { from = max(from, Date()) }
        guard end > from else { return 0 }

        let taskBlocks = dayTasks
            .filter { $0.status != .completed && $0.status != .cancelled }
            .compactMap { task in task.scheduledStart.flatMap { start in task.scheduledEnd.map { (start, $0) } } }
        let busy = (taskBlocks + calendarService.events(on: day).map { ($0.start, $0.end) })
            .map { (max($0.0, from), min($0.1, end)) }
            .filter { $0.0 < $0.1 }
            .sorted { $0.0 < $1.0 }

        var taken: TimeInterval = 0
        var cursor = from
        for (start, stop) in busy where stop > cursor {
            taken += stop.timeIntervalSince(max(start, cursor))
            cursor = stop
        }
        return max(0, Int((end.timeIntervalSince(from) - taken) / 60))
    }

    private struct Segment: Identifiable {
        let id = UUID()
        let start: Double
        let length: Double
        let color: Color
    }

    private func taskSegments(_ dayTasks: [TaskItem]) -> [Segment] {
        dayTasks.compactMap { task in
            guard let start = task.scheduledStart, calendar.isDate(start, inSameDayAs: day) else { return nil }
            let end = task.scheduledEnd ?? start.addingTimeInterval(TimeInterval((task.estimate ?? 0) * 60))
            let length = min(1.0, end.timeIntervalSince(start) / (24 * 3600))
            let color = task.status == .completed ? Theme.accent : Theme.accent.opacity(0.4)
            return Segment(start: dayFraction(of: start), length: length, color: color)
        }
    }
}

// Single arc slice on the dial
struct ArcSlice: View {
    let start: Double      // 0.0 = top
    let length: Double     // fraction of full circle
    let color: Color
    let lineWidth: CGFloat

    var body: some View {
        Canvas { context, size in
            let radius = size.width / 2 - lineWidth / 2
            let center = CGPoint(x: size.width / 2, y: size.height / 2)

            let startAngle = (start * 360 - 90) * .pi / 180
            let endAngle = ((start + length) * 360 - 90) * .pi / 180

            var path = Path()
            path.addArc(
                center: center,
                radius: radius,
                startAngle: .radians(startAngle),
                endAngle: .radians(endAngle),
                clockwise: false
            )

            context.stroke(path, with: .color(color), lineWidth: lineWidth)
        }
    }
}
