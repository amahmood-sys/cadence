import SwiftUI

/// One row of a day list, shared by Day and Schedule so the two can't drift apart. The circle
/// only ever marks the task complete; tapping anywhere else on the row opens the task.
struct DayRow: View {
    let time: String
    let title: String
    var subtitle: String?
    var isNext = false
    var isDone = false
    var onToggle: () -> Void = {}
    var onOpen: (() -> Void)?
    var onDelete: (() -> Void)?
    var deleteLabel = "Delete"

    var body: some View {
        HStack(spacing: 4) {
            Text(time)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 72, alignment: .leading)

            // Drawn at 22pt inside a 44pt hit area. The negative inset pulls the circle toward
            // the time column so the title still lines up with the header text above.
            Button(action: onToggle) { circle }
                .buttonStyle(.plain)
                .accessibilityLabel(isDone ? "Mark \(title) incomplete" : "Mark \(title) complete")
                .frame(width: 44, height: 44)
            .padding(.leading, -10)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .fontWeight(isNext ? .bold : .regular)
                    .foregroundStyle(isDone ? .secondary : .primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .onTapGesture { onOpen?() }
        .contextMenu {
            if let onDelete {
                Button(role: .destructive, action: onDelete) {
                    Label(deleteLabel, systemImage: "trash")
                }
            }
        }
    }

    @ViewBuilder
    private var circle: some View {
        if isDone {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 22, height: 22)
                .background(Theme.accent, in: Circle())
        } else {
            Circle()
                .strokeBorder(Color(.systemGray), lineWidth: 2)
                .frame(width: 22, height: 22)
        }
    }
}
