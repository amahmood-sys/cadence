import SwiftUI

/// First-launch tour. Shown once, gated by `cadence.introSeen` in RootView.
struct IntroView: View {
    let onDone: () -> Void
    @State private var page = 0

    private struct Page {
        let icon: String
        let title: String
        let body: String
    }

    // Claims here are verified against the code: no networking, FoundationModels parser with an
    // offline fallback, Siri intent + read-only Reminders import, widgets + Live Activity,
    // optional CloudKit sync.
    private let pages = [
        Page(icon: "text.bubble", title: "Just say it",
             body: "Type a task the way you'd say it — “history essay thurs 1hr” — and Cadence works out the title, day and length."),
        Page(icon: "apple.intelligence", title: "AI that stays on your iPhone",
             body: "Understanding runs on Apple's on-device model. Nothing leaves your phone, and capture still works offline without it."),
        Page(icon: "checkmark.circle", title: "You approve every plan",
             body: "Cadence suggests free time around your calendar. Nothing is scheduled until you tap Approve."),
        Page(icon: "mic.circle", title: "Add from anywhere",
             body: "Say “Add to Cadence” to Siri, or bring in tasks you already keep in Reminders."),
        Page(icon: "timer", title: "Focus, on your Lock Screen",
             body: "Work is split into focus blocks and breaks, with a live timer on the Lock Screen and Dynamic Island."),
        Page(icon: "square.grid.2x2", title: "Widgets for your day",
             body: "Add Cadence to your Home or Lock Screen to see what's next, and tick tasks off right from the widget."),
        Page(icon: "moon.stars", title: "A gentle look back",
             body: "Quick morning and evening check-ins, with a short read-back of your day written on your device."),
        Page(icon: "lock.icloud", title: "No account needed",
             body: "Everything works offline. If you like, sync between your devices through your own iCloud.")
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { i in
                    VStack(spacing: 20) {
                        Spacer()
                        Image(systemName: pages[i].icon)
                            .font(.system(size: 72, weight: .regular))
                            .foregroundStyle(Theme.accent)
                            .padding(.bottom, 8)
                        Text(pages[i].title)
                            .font(.largeTitle.bold())
                            .multilineTextAlignment(.center)
                        Text(pages[i].body)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .padding(.horizontal, 32)
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))

            Button {
                if page < pages.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    onDone()
                }
            } label: {
                Text(page < pages.count - 1 ? "Continue" : "Get started")
                    .font(.headline)
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Theme.accent, in: Capsule())
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.bottom, 12)

            // Keeps the button's position fixed instead of collapsing on the last page.
            Button("Skip", action: onDone)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .opacity(page < pages.count - 1 ? 1 : 0)
                .padding(.bottom, 16)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .fontDesign(.rounded)
    }
}
