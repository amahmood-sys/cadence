import SwiftUI
import SwiftData

/// Shown once, on first launch. Walks through each part of the app, then asks for notification
/// and calendar access on their own screens — so the system prompts arrive with a reason
/// attached instead of firing cold the moment the app opens.
struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Query private var preferences: [Preferences]

    let calendarService: CalendarService
    let onFinish: () -> Void

    @State private var page = 0
    @State private var isRequesting = false

    private enum Kind { case guide, notifications, calendar }

    private struct Page {
        let kind: Kind
        let symbol: String
        let title: String
        let body: String
    }

    private let pages: [Page] = [
        Page(kind: .guide, symbol: "calendar.badge.clock",
             title: "Welcome to Cadence",
             body: "Plan your day in plain language, work through it with a focus timer, and look back on it at night."),
        Page(kind: .guide, symbol: "plus.circle.fill",
             title: "Capture anything",
             body: "Tap + and type the way you'd say it — \"gym tomorrow at 6\" or \"essay due Friday, 2 hours\". Cadence suggests a time that fits your day, and nothing is saved until you confirm. It all works offline."),
        Page(kind: .guide, symbol: "sun.max.fill",
             title: "Day and Schedule",
             body: "Day shows today's timeline. Schedule lists every task across the coming days, plus anything without a time yet. Tap a task to edit it, or press and hold to delete it."),
        Page(kind: .guide, symbol: "timer",
             title: "Focus",
             body: "Open a task and tap Focus for a timer with work and break blocks. It keeps counting even when you leave the app."),
        Page(kind: .guide, symbol: "flame.fill",
             title: "Habits",
             body: "On the Habits tab, tap + to add one, then tap it each day to check in. The grid fills in as you go."),
        Page(kind: .guide, symbol: "moon.stars.fill",
             title: "Reflect",
             body: "A short morning or evening check-in. Tap Analyze for a read-back of your day. Your journal stays on your device."),
        Page(kind: .notifications, symbol: "bell.badge.fill",
             title: "Stay on track",
             body: "Cadence can remind you a few minutes before a task starts, and nudge you to reflect in the evening. You can change this any time in Settings."),
        Page(kind: .calendar, symbol: "calendar",
             title: "Work around your calendar",
             body: "Cadence reads your calendar so it never suggests a time that clashes with something you've already got. It doesn't change your calendars unless you turn on calendar sync in Settings."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    pageView(pages[index]).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            actions
                .padding(.horizontal, 28)
                .padding(.bottom, 24)
        }
        .background(Theme.canvas)
        .animation(.snappy, value: page)
    }

    private func pageView(_ page: Page) -> some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: page.symbol)
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(height: 80)
            Text(page.title)
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text(page.body)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
    }

    @ViewBuilder
    private var actions: some View {
        let current = pages[page]
        VStack(spacing: 12) {
            switch current.kind {
            case .guide:
                primaryButton("Next") { advance() }
                // Keeps both rows' height identical so the primary button doesn't jump
                // between guide pages and permission pages.
                secondaryButton("Skip the tour") { page = pages.firstIndex { $0.kind == .notifications } ?? page }
            case .notifications:
                primaryButton("Allow notifications") {
                    await requestNotifications()
                    advance()
                }
                secondaryButton("Not now") {
                    // Someone who allowed notifications before seeing this tour keeps them.
                    Task { applyNotificationChoice(granted: await NotificationService.isAuthorized()) }
                    advance()
                }
            case .calendar:
                primaryButton("Connect calendar") {
                    await calendarService.requestAccess()
                    calendarService.refresh(from: Date())
                    onFinish()
                }
                secondaryButton("Not now") { onFinish() }
            }
        }
    }

    private func primaryButton(_ title: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task {
                isRequesting = true
                await action()
                isRequesting = false
            }
        } label: {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .foregroundStyle(.white)
        }
        .disabled(isRequesting)
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(height: 32)
            .disabled(isRequesting)
    }

    private func advance() {
        page = min(page + 1, pages.count - 1)
    }

    private func requestNotifications() async {
        let granted = await NotificationService.requestAuthorization()
        applyNotificationChoice(granted: granted)
    }

    /// A declined prompt switches the reminder toggles off, so Settings never shows reminders
    /// as "on" when the system will silently drop every one of them.
    private func applyNotificationChoice(granted: Bool) {
        guard !granted, let prefs = preferences.first else { return }
        prefs.notificationsEnabled = false
        prefs.reflectionPromptEnabled = false
        try? context.save()
    }
}
