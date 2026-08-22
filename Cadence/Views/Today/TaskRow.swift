import SwiftUI
import UIKit

struct TaskRow: View {
    let task: TaskItem
    var showTime = true
    var onToggleComplete: () -> Void
    var onStartFocus: (() -> Void)?
    var onOpen: (() -> Void)?
    var onDelete: (() -> Void)?

    /// Travel at which releasing commits to the delete.
    private let deleteThreshold: CGFloat = 92
    /// Ceiling on travel beyond the threshold. Resistance approaches this asymptotically, so
    /// pulling harder always moves something — it just moves less and less.
    private let rubberBandRange: CGFloat = 52
    /// Long enough to read as a deliberate exit, short enough not to delay the list closing up.
    private let removalDuration: TimeInterval = 0.22

    @State private var dragOffset: CGFloat = 0
    @State private var isPastThreshold = false
    /// Latched axis for the current gesture; nil until there is enough travel to tell.
    @State private var isHorizontal: Bool?
    @State private var isSwiping = false
    @State private var isRemoving = false
    @State private var rowSize: CGSize?

    private var offset: CGFloat {
        // Clears the row's own width so it exits fully instead of stopping mid-screen.
        isRemoving ? -(rowSize?.width ?? 600) : dragOffset
    }

    /// 0 at rest, 1 at the point the swipe would delete — drives the reveal so the red and the
    /// trash grow with the finger instead of snapping in at a cutoff.
    private var progress: CGFloat {
        min(1, abs(dragOffset) / deleteThreshold)
    }

    /// Free travel up to the threshold, then rubber-band resistance past it.
    private func resisted(_ translation: CGFloat) -> CGFloat {
        let pull = min(0, translation)
        guard pull < -deleteThreshold else { return pull }
        let excess = -pull - deleteThreshold
        return -(deleteThreshold + rubberBandRange * (1 - exp(-excess / rubberBandRange)))
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                guard onDelete != nil, !isRemoving else { return }

                // Decide the axis once and hold it for the rest of the gesture. Re-testing
                // every update meant a swipe that wobbled vertically kept dropping out and
                // the row stuck, which read as the swipe not being recognised at all.
                if isHorizontal == nil {
                    let dx = abs(value.translation.width)
                    let dy = abs(value.translation.height)
                    guard max(dx, dy) > 6 else { return }
                    isHorizontal = dx > dy
                    // Pulls the row's buttons out of hit testing the instant the swipe is
                    // recognised, which cancels the press the finger already started. Without
                    // it a short swipe springs back and still fires the tap underneath it.
                    if isHorizontal == true { isSwiping = true }
                }
                guard isHorizontal == true else { return }

                dragOffset = resisted(value.translation.width)

                let past = dragOffset <= -deleteThreshold
                // Fires on the way in only: the row confirms the commit under the finger, so
                // the delete is never a surprise on release.
                if past, !isPastThreshold {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                isPastThreshold = past
            }
            .onEnded { value in
                isPastThreshold = false
                let wasHorizontal = isHorizontal == true
                isHorizontal = nil
                // Held a beat past the gesture so the touch-up itself cannot land on a button
                // underneath. SwiftUI does not guarantee whether a drag's end or a Button's
                // action fires first, and losing that race opened the focus screen on a swipe.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { isSwiping = false }

                // Read the gesture's own translation, not the last value onChanged happened
                // to see — a fast flick can coalesce into almost no updates, and it should
                // still count as having crossed.
                let released = wasHorizontal ? resisted(value.translation.width) : dragOffset

                guard let onDelete, released <= -deleteThreshold else {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) { dragOffset = 0 }
                    return
                }

                // Slide out and collapse first, then tell the parent — so the row is already
                // gone visually by the time it leaves the list, and the rows below close the
                // gap instead of the row blinking out from under them.
                withAnimation(.easeOut(duration: removalDuration)) {
                    isRemoving = true
                } completion: {
                    onDelete()
                }
            }
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            deleteBackdrop

            rowContent
                .background(Theme.surface)
                .offset(x: offset)
                .allowsHitTesting(!isSwiping)
        }
        .contentShape(Rectangle())
        // Simultaneous, not `.gesture`: the title is a Button spanning most of the row, and a
        // plain parent gesture loses to a child Button's own recogniser — so swipes starting
        // anywhere on the text were being swallowed. Buttons still cancel themselves once the
        // finger travels, so taps are unaffected.
        .simultaneousGesture(swipeGesture)
        // Keeps its natural height while the frame below collapses to zero, so the content
        // gets clipped away instead of squashed.
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            // Measured at rest only — reading it mid-collapse would overwrite the height the
            // collapse is animating from.
            guard !isRemoving else { return }
            rowSize = size
        }
        .frame(height: isRemoving ? 0 : rowSize?.height, alignment: .top)
        .clipped()
        .opacity(isRemoving ? 0 : 1)
    }

    /// Assembled, not laid out as fixed slots — a task may carry no time, no duration, or
    /// neither, and any of those must drop out cleanly instead of leaving a stray separator or
    /// a made-up number.
    private var metaParts: [String] {
        var parts: [String] = []
        if showTime {
            if let start = task.scheduledStart, let end = task.scheduledEnd {
                // Anything not from today names its day: a bare "2:00 PM" on work carried over
                // from Friday reads as this afternoon.
                parts.append(Calendar.current.isDateInToday(start)
                             ? Format.range(start, end)
                             : "\(Format.relativeDay(start)), \(Format.range(start, end))")
            } else {
                parts.append("Unscheduled")
            }
        }
        if let estimate = task.estimate {
            parts.append(Format.duration(minutes: estimate))
        }
        if task.actualMinutes > 0 {
            parts.append("took \(Format.duration(minutes: task.actualMinutes))")
        }
        return parts
    }

    private var deleteBackdrop: some View {
        ZStack(alignment: .trailing) {
            Color.red.opacity(progress)
            Image(systemName: "trash.fill")
                .font(.title3)
                .foregroundStyle(.white)
                // Grows into place with the swipe instead of sitting at full size behind the row.
                .scaleEffect(0.55 + 0.45 * progress)
                .opacity(progress)
                .padding(.trailing, 28)
        }
    }

    private var rowContent: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onToggleComplete) {
                Image(systemName: task.status == .completed ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(task.status == .completed ? Theme.accent : .secondary)
                    // Morphs between the two glyphs instead of hard-cutting.
                    .contentTransition(.symbolEffect(.replace.downUp))
                    .symbolEffect(.bounce, value: task.status == .completed)
            }
            .buttonStyle(.plain)

            Button { onOpen?() } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                Text(task.title)
                    .font(.body)
                    .fontWeight(.medium)
                    .strikethrough(task.status == .completed, color: .secondary)
                    .foregroundStyle(task.status == .completed ? .secondary : .primary)
                if !task.details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Image(systemName: "text.alignleft")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                }

                if !metaParts.isEmpty {
                    Text(metaParts.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let explanation = PriorityEngine.explanation(for: task) {
                    Text(explanation)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(onOpen == nil)

            Spacer(minLength: 8)

            if let onStartFocus, task.status.isOpen {
                Button(action: onStartFocus) {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Start focus session for \(task.title)")
            }
        }
        .padding(.vertical, 6)
    }
}

struct CalendarEventRow: View {
    let event: BusyInterval

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.body)
                    .foregroundStyle(.secondary)
                Text(Format.range(event.start, event.end))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .padding(.vertical, 6)
    }
}
