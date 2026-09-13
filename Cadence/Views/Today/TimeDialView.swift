import SwiftUI
import SwiftData

/// 24-hour circular dial showing time allocation: completed (moss), booked (accent), free (gray).
/// Center shows remaining booked time. "Now" marker is a 2pt line at current hour.
/// Starts at 6 AM (top), runs clockwise to 12 AM (left).
struct TimeDialView: View {
    @Query private var tasks: [TaskItem]
    let now: Date
    let calendar: Calendar

    var body: some View {
        // Computed once per render and threaded through — `todayTasks` is read by four
        // different places below (legend ×3, center text, arcs), and was previously
        // re-filtering the full task list from scratch on each of those reads.
        let todayTasks = todayTasks

        VStack(spacing: 16) {
            // Dial: 210×210, centered
            dialContent(todayTasks)

            // Legend: three entries with 6pt dots
            HStack(spacing: 20) {
                legendItem("DONE", Format.duration(minutes: doneMinutes(todayTasks)), Theme.moss)
                legendItem("BOOKED", Format.duration(minutes: bookedMinutes(todayTasks)), Theme.slate)
                legendItem("FREE", Format.duration(minutes: freeMinutes(todayTasks)), Color.primary.opacity(0.09))
            }
            .font(.system(size: 9.5, weight: .regular, design: .monospaced))
            .foregroundStyle(.secondary)
        }
    }

    /// The ring, arcs, now-marker and center text all live in a fixed 210×210 box (`ring`), and
    /// the hour-tick labels sit in a larger 260×260 box around it. Ticks are drawn at radius 125
    /// — outside the ring's own 105pt radius — so they need that extra room reserved, or they
    /// render past the dial's reported bounds and overlap whatever comes after it in the VStack.
    private func dialContent(_ todayTasks: [TaskItem]) -> some View {
        ZStack {
            ring(todayTasks)

            // Hour ticks outside the ring: 6A, 12P, 6P, 12A (mono 8.5)
            hourTick("6A", hourAngle: 0)    // 6 AM at top
            hourTick("12P", hourAngle: 90)  // 12 PM at right
            hourTick("6P", hourAngle: 180)  // 6 PM at bottom
            hourTick("12A", hourAngle: 270) // 12 AM at left
        }
        .frame(width: 260, height: 260)
    }

    private func ring(_ todayTasks: [TaskItem]) -> some View {
        ZStack {
            // Background track: 12pt stroke, 9% ink
            Circle()
                .stroke(Color.primary.opacity(0.09), lineWidth: 12)

            // Arcs for each segment — one per task, positioned at its actual scheduled time
            ForEach(Array(taskSegments(todayTasks).enumerated()), id: \.offset) { idx, segment in
                ArcSlice(
                    start: segment.startFraction,
                    length: segment.lengthFraction,
                    color: segment.color,
                    lineWidth: 12
                )
            }

            // "Now" marker: 2pt line from radius 90 to 105, i.e. just outside the track
            nowMarker

            // Center text: serif 38 booked time + 12.5 "still booked"
            VStack(spacing: 2) {
                Text(Format.duration(minutes: bookedMinutes(todayTasks)))
                    .font(.system(size: 38, weight: .semibold, design: .default))
                    .tracking(-0.3)
                Text("still booked")
                    .font(.system(size: 12.5, weight: .regular, design: .default))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 210, height: 210)
    }

    /// Converts a wall-clock time to a 0–1 fraction of the dial, where 0 = 6 AM (the dial's top /
    /// reference point) and the fraction wraps forward through the rest of the day from there.
    /// Shared by the now-marker and the per-task arcs so they always agree on where "now" and a
    /// task's scheduled time land on the ring.
    private func dayFraction(of date: Date) -> Double {
        let hour = Double(calendar.component(.hour, from: date))
        let minute = Double(calendar.component(.minute, from: date))
        let raw = (hour * 60 + minute - 360 + 1440).truncatingRemainder(dividingBy: 1440)
        return raw / 1440
    }

    /// Sized and positioned within its own 210×210 box (matching `ring`) so the rotation anchor
    /// lands on the dial's true center and the mark sweeps the ring's outer edge, not the middle
    /// of the center text.
    private var nowMarker: some View {
        let angle = dayFraction(of: now) * 360

        return Rectangle()
            .fill(Color.primary.opacity(0.3))
            .frame(width: 2, height: 16)
            .frame(width: 210, height: 210, alignment: .top)
            .rotationEffect(.degrees(angle), anchor: .center)
    }

    private func hourTick(_ label: String, hourAngle: Double) -> some View {
        let radians = hourAngle * .pi / 180
        let offsetRadius = 125.0

        return Text(label)
            .font(.system(size: 8.5, weight: .regular, design: .monospaced))
            .foregroundStyle(.secondary.opacity(0.6))
            .offset(
                x: sin(radians) * offsetRadius,
                y: -cos(radians) * offsetRadius
            )
    }

    private func legendItem(_ label: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text("\(label) \(value)")
        }
    }

    // MARK: - Calculations

    private var todayTasks: [TaskItem] {
        tasks.filter { task in
            guard task.status != .cancelled else { return false }
            if let start = task.scheduledStart, calendar.isDate(start, inSameDayAs: now) {
                return true
            }
            // A carried-over task keeps its original (earlier) scheduledStart even once
            // completed today — without this, finishing it made it vanish from the dial's
            // math entirely instead of counting toward today's "done" total.
            return task.status == .completed && calendar.isDateInToday(task.completedAt ?? .distantPast)
        }
    }

    /// Actual tracked time only — never the estimate. A task completed without ever being
    /// started or timed has `actualMinutes == 0`, and should show as 0 done, not as however
    /// long it was guessed to take.
    private func doneMinutes(_ todayTasks: [TaskItem]) -> Int {
        todayTasks
            .filter { $0.status == .completed }
            .reduce(0) { $0 + $1.actualMinutes }
    }

    private func bookedMinutes(_ todayTasks: [TaskItem]) -> Int {
        todayTasks
            .filter { $0.status != .completed && $0.status != .cancelled && $0.scheduledStart != nil }
            .reduce(0) { $0 + ($1.estimate ?? 0) }
    }

    private func freeMinutes(_ todayTasks: [TaskItem]) -> Int {
        max(0, (24 * 60) - doneMinutes(todayTasks) - bookedMinutes(todayTasks))
    }

    private struct DaySegment {
        let startFraction: Double  // 0.0 = 6 AM
        let lengthFraction: Double
        let color: Color
    }

    /// One arc per scheduled task, positioned at its own `scheduledStart` rather than stacked as
    /// aggregate totals from the top of the dial. The background track already reads as "free"
    /// wherever nothing is drawn on top of it, so no explicit free-time arc is needed.
    private func taskSegments(_ todayTasks: [TaskItem]) -> [DaySegment] {
        todayTasks.compactMap { task -> DaySegment? in
            guard let start = task.scheduledStart else { return nil }
            let end = task.scheduledEnd ?? start.addingTimeInterval(TimeInterval((task.estimate ?? 0) * 60))
            let length = min(1.0, end.timeIntervalSince(start) / (24 * 3600))
            let color = task.status == .completed ? Theme.moss : Theme.slate
            return DaySegment(startFraction: dayFraction(of: start), lengthFraction: length, color: color)
        }
    }
}

// Single arc slice on the dial
struct ArcSlice: View {
    let start: Double      // 0.0 = 6 AM (top)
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

#Preview {
    TimeDialView(now: Date(), calendar: .current)
        .padding()
        .modelContainer(for: TaskItem.self, inMemory: true)
}
