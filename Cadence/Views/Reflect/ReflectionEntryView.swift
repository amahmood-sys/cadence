import SwiftUI
import SwiftData

/// The question flow for one session. Morning and evening ask different things, so the body
/// switches on the entry's kind instead of showing one generic form.
struct ReflectionEntryView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Bindable var reflection: Reflection
    var onFinish: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    switch reflection.kind {
                    case .morning: morning
                    case .evening: evening
                    }
                }
                .padding(.horizontal, 26)
                .padding(.top, 12)
                .padding(.bottom, 60)
            }
            .background(Theme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .dismissKeyboardOnTap()
            .navigationTitle(reflection.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            // Swiping the sheet down skips Close; a written entry would otherwise be left to autosave.
            .onDisappear { save() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { save(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        save()
                        onFinish()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!reflection.hasContent)
                }
            }
        }
    }

    // MARK: - Morning

    private var morning: some View {
        VStack(alignment: .leading, spacing: 30) {
            question("How well did you sleep?") {
                HStack(spacing: 8) {
                    ForEach(SleepQuality.allCases) { quality in
                        chip(
                            quality.rawValue,
                            selected: reflection.sleepQuality == quality.rawValue
                        ) {
                            reflection.sleepQuality =
                                reflection.sleepQuality == quality.rawValue ? "" : quality.rawValue
                        }
                    }
                }
            }

            question("What's your main focus for today?") {
                // Free-form wrapping so the chips reflow instead of scrolling off-screen.
                FlowLayout(spacing: 8) {
                    ForEach(FocusArea.allCases) { area in
                        chip(
                            area.rawValue,
                            symbol: area.symbol,
                            selected: reflection.focusAreas.contains(area.rawValue)
                        ) {
                            if let index = reflection.focusAreas.firstIndex(of: area.rawValue) {
                                reflection.focusAreas.remove(at: index)
                            } else {
                                reflection.focusAreas.append(area.rawValue)
                            }
                        }
                    }
                }
            }

            question("What do you plan to do today?") {
                field($reflection.plannedWork)
            }
        }
    }

    // MARK: - Evening

    private var evening: some View {
        VStack(alignment: .leading, spacing: 30) {
            question("How did the day go?") { field($reflection.accomplishments) }
            question("What got in the way?") { field($reflection.difficulties) }
            question("How did you feel, and why?") { field($reflection.feelings) }
            question("What would you change tomorrow?") { field($reflection.improvements) }
        }
    }

    // MARK: - Pieces

    private func question<Content: View>(
        _ text: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text)
                .font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func field(_ text: Binding<String>) -> some View {
        TextField("", text: text, axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(3...8)
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func chip(
        _ label: String,
        symbol: String? = nil,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol).font(.caption)
                }
                Text(label).font(.subheadline)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(
                selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.surface),
                in: Capsule()
            )
            // Not white: dark-mode accents are light, and Black & White's is white itself.
            .foregroundStyle(selected ? AnyShapeStyle(Theme.onAccent) : AnyShapeStyle(.primary))
        }
        .buttonStyle(.plain)
    }

    private func save() {
        reflection.updatedAt = Date()
        try? context.save()
    }
}

/// Minimal wrapping stack. SwiftUI has no built-in flow layout, and a horizontal ScrollView
/// would hide options off the edge.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
