import SwiftUI
import SwiftData
import Combine

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var preferences: [Preferences]
    @Query private var reminderRules: [ReminderRule]
    @State private var selection: Destination = .day
    @State private var calendarService = CalendarService()
    @State private var undo = UndoCenter()
    @State private var focus = FocusSessionController()
    @State private var navigator = Navigator()
    @State private var capture = CaptureModel()
    @State private var showCapture = false
    @State private var showGoalComposer = false
    @State private var showHabitComposer = false

    // Drives phase advancement from the root, so a session keeps moving when its screen is closed.
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    enum Destination: Hashable {
        case day, schedule, goals, habits, reflect
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Day", systemImage: "sun.max", value: Destination.day) {
                TodayView()
            }
            Tab("Schedule", systemImage: "tray.full", value: Destination.schedule) {
                ScheduleView()
            }
            Tab("Goals", systemImage: "target", value: Destination.goals) {
                GoalsListView()
            }
            Tab("Habits", systemImage: "flame", value: Destination.habits) {
                HabitsListView()
            }
            Tab("Reflect", systemImage: "moon.stars", value: Destination.reflect) {
                ReflectView()
            }
        }
        .overlay(alignment: .top) {
            // Store creation failed and fell back to memory-only — nothing typed this launch
            // will be saved. Surfaced, not swallowed, same rule this app applies everywhere else.
            if AppContainer.didFallBackToMemory {
                Label("Cadence couldn't open your saved data this launch — nothing will be saved until you restart the app.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(.red.opacity(0.9), in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
        }
        // An overlay, not a safe-area inset — an inset here sits on top of the tab bar
        // and makes the tabs untappable.
        .overlay(alignment: .bottom) {
            if focus.isActive && !navigator.showFocusScreen {
                FocusMiniBar { navigator.showFocusScreen = true }
                    .padding(.leading, 20)
                    // Sits beside the FAB at the same height rather than stacked above it —
                    // trailing padding clears the button's own 20pt inset plus its 56pt width.
                    .padding(.trailing, 20 + 56 + 12)
                    .padding(.bottom, 58)
            } else if let pending = undo.pending {
                UndoToast(pending: pending) { undo.undo() }
                    .padding(.horizontal, 20)
                    // Clears the add button, which spans 58-114pt up from the bottom.
                    .padding(.bottom, 130)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // Hidden on Reflect: that screen is for writing, and a floating button would
            // both distract and sit over the journal fields.
            if selection != .reflect {
                CaptureButton {
                    // Same button, different meaning per tab — it adds whatever that tab is
                    // a list of, rather than always meaning "capture a task".
                    if selection == .goals {
                        showGoalComposer = true
                    } else if selection == .habits {
                        showHabitComposer = true
                    } else {
                        showCapture = true
                    }
                }
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.2), value: selection)
        .animation(.snappy(duration: 0.25), value: focus.isActive)
        .sheet(isPresented: $showCapture) {
            CaptureSheet(capture: capture)
        }
        .sheet(isPresented: $showGoalComposer) {
            GoalComposerView(goal: nil)
        }
        .sheet(isPresented: $showHabitComposer) {
            HabitComposerView(habit: nil)
        }
        .tint(Theme.accent)
        // Cascades SF Rounded to every label below, so the whole app reads softer.
        .fontDesign(.rounded)
        .sheet(isPresented: Binding(
            get: { navigator.showSettings },
            set: { navigator.showSettings = $0 }
        )) {
            // Create the record on demand instead of showing an empty sheet if it's missing.
            SettingsView(preferences: preferences.first ?? makePreferences())
        }
        .fullScreenCover(isPresented: Binding(
            get: { navigator.showFocusScreen },
            set: { navigator.showFocusScreen = $0 }
        )) {
            if let task = focus.task {
                FocusSessionView(task: task)
            }
        }
        // These must stay outside every presentation modifier above. A sheet or cover is
        // hosted by the modifier it is attached to, so anything injected *after* that
        // modifier never reaches the presented view — and a missing @Environment object is
        // a hard trap, not a warning.
        .environment(calendarService)
        .environment(undo)
        .environment(focus)
        .environment(navigator)
        // Phases keep elapsing while the app is suspended, so catch up on the way back in.
        .onReceive(tick) { _ in focus.advanceIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            focus.advanceIfNeeded()
            refillRandomReminders()
            WidgetBridge.refresh(context: context)
        }
        .onChange(of: preferences.first?.themeRawValue) { _, _ in
            applyTheme()
        }
        .task {
            ensurePreferences()
            applyTheme()
            await NotificationService.requestAuthorization()
            await calendarService.requestAccess()
            calendarService.refresh(from: Date())
            refillRandomReminders()
            // Sync used to run here too, gated on a manually-picked file — CloudKit mirrors
            // in the background on its own now, no explicit trigger needed.
            WidgetBridge.refresh(context: context)
            UserDefaults.standard.removeObject(forKey: "cadence.sync.bookmark")
            UserDefaults.standard.removeObject(forKey: "cadence.sync.lastSynced")
        }
    }

    /// One-shot notifications can't repeat at an unpredictable time, so the random-window
    /// features schedule a rolling batch of individual days instead. Re-running this on every
    /// foreground keeps that window topped up as days fall off the front of it — cheap and
    /// idempotent, since `NotificationService` replaces by identifier rather than duplicating.
    private func refillRandomReminders() {
        if let prefs = preferences.first, prefs.randomQuoteNotificationsEnabled {
            NotificationService.scheduleRandomQuoteNotifications(
                windowStartMinutes: prefs.randomQuoteWindowStartMinutes,
                windowEndMinutes: prefs.randomQuoteWindowEndMinutes
            )
        }
        for rule in reminderRules where rule.isEnabled && rule.repeatPattern == .random {
            NotificationService.scheduleReminderRule(rule)
        }
    }

    private func makePreferences() -> Preferences {
        let record = Preferences()
        context.insert(record)
        try? context.save()
        return record
    }

    private func ensurePreferences() {
        guard preferences.isEmpty else { return }
        context.insert(Preferences())
        try? context.save()
    }

    private func applyTheme() {
        ThemeManager.shared.selected = preferences.first?.theme ?? .slate
    }
}
