import SwiftUI
import SwiftData
import Combine
import EventKit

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
    @AppStorage("cadence.introSeen") private var introSeen = false
    @AppStorage("cadence.whatsNewSeen") private var whatsNewSeen = ""

    // Drives phase advancement from the root, so a session keeps moving when its screen is closed.
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    enum Destination: Hashable {
        case day, schedule, reflect
    }

    var body: some View { content }

    private var content: some View {
        TabView(selection: $selection) {
            Tab("Day", systemImage: "sun.max", value: Destination.day) {
                TodayView()
                    .readableColumn()
            }
            Tab("Schedule", systemImage: "tray.full", value: Destination.schedule) {
                ScheduleView()
                    .readableColumn()
            }
            Tab("Reflect", systemImage: "moon.stars", value: Destination.reflect) {
                ReflectView()
                    .readableColumn()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .safeAreaInset(edge: .top) {
            if AppContainer.isUsingFallbackStore {
                fallbackStoreBanner
            }
        }
        // An overlay, not a safe-area inset — an inset here sits on top of the tab bar
        // and makes the tabs untappable.
        .overlay(alignment: .bottom) {
            // Kept after the session finishes: its time is only saved from the finished screen.
            if (focus.isActive || focus.finished) && !navigator.showFocusScreen {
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
                CaptureButton { showCapture = true }
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.2), value: selection)
        .animation(.snappy(duration: 0.25), value: focus.task == nil)
        .sheet(isPresented: $showCapture) {
            CaptureSheet(capture: capture)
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
        .fullScreenCover(isPresented: Binding(get: { !introSeen }, set: { introSeen = !$0 })) {
            IntroView {
                // A new install has nothing to compare against, so it skips What's new.
                whatsNewSeen = WhatsNewView.release
                introSeen = true
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { introSeen && whatsNewSeen != WhatsNewView.release },
            set: { if !$0 { whatsNewSeen = WhatsNewView.release } }
        )) {
            WhatsNewView { whatsNewSeen = WhatsNewView.release }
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
        // Mirrors the Settings switch into the service. `initial: true` matters: the stored
        // preference may not be in the query yet when `.task` first runs, and reading it only
        // once there left calendar events showing after a relaunch with the switch off.
        .onChange(of: preferences.first?.calendarEnabled, initial: true) { _, enabled in
            calendarService.isEnabled = enabled ?? true
            calendarService.refresh(from: Date())
        }
        .onChange(of: scenePhase) { _, phase in
            // Before the guard: going inactive is what breaks a recorded focus session.
            focus.sceneChanged(active: phase == .active)
            guard phase == .active else { return }
            FocusRecorder.sweepOldClips()
            dedupePreferences()
            refillRandomReminders()
            // Events added in Calendar while Cadence was in the background.
            calendarService.refresh(from: Date())
            applyWidgetCompletions()
            // Catches the widget up on whatever iCloud merged in while this device was closed.
            WidgetBridge.refresh(context: context)
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            calendarService.refresh(from: Date())
        }
        // `initial: true` covers a cold launch, where the intent ran before this view existed.
        .onChange(of: CaptureInbox.shared.pending, initial: true) { _, text in
            guard let text else { return }
            CaptureInbox.shared.pending = nil
            // Not over a proposal already being reviewed — that one would be silently replaced.
            guard capture.proposal == nil else { return }
            capture.input = text
            // An already-open sheet won't re-run its appear hook, so it just gets the text.
            capture.submitOnAppear = !showCapture
            showCapture = true
        }
        .onChange(of: preferences.count) { _, _ in dedupePreferences() }
        .onChange(of: preferences.first?.themeRawValue) { _, _ in
            applyTheme()
        }
        .task {
            // The Lock Screen / Island buttons run in this process and reach the session
            // through these hooks.
            FocusIntentBridge.togglePause = { focus.isPaused ? focus.resume() : focus.pause() }
            FocusIntentBridge.finishEarly = { if focus.isActive { focus.finishEarly() } }
            focus.restore(context: context)
            if !focus.isActive {
                FocusSessionController.endOrphanedActivities()
                // A session's alerts are queued up front, so ones from a session that died with
                // the app would keep firing. 64 is iOS's pending-notification cap, so it covers any plan.
                NotificationService.cancelFocusAlerts(count: 64)
            }
            ensurePreferences()
            // After `restore`, so a widget tick on the task being focused banks its time.
            applyWidgetCompletions()
            applyTheme()
            FocusRecorder.sweepOldClips()
            #if DEBUG
            ScreenshotSeed.runIfRequested(context)
            await ScreenshotSeed.seedReelCalendar()
            #endif
            // Permission prompts would otherwise cover the intro on first launch.
            while !introSeen { try? await Task.sleep(for: .milliseconds(300)) }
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
        // Widgets and the Live Activity both hand back a `cadence://<host>` URL rather than
        // deep-linking into specific model objects — there's nowhere stable to land a widget
        // tap except "the right tab" (or the already-running focus screen), so host alone
        // is enough to route.
        .onOpenURL { url in
            switch url.host {
            case "today": selection = .day
            case "reflect": selection = .reflect
            case "focus": if focus.isActive || focus.finished { navigator.showFocusScreen = true }
            default: break
            }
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
        // Every rule, not just random ones: repeating ones were only ever scheduled from the
        // Settings control, so a fresh install, a reinstall or a second iCloud device showed
        // them on and never fired them. Re-adding replaces by identifier.
        for rule in reminderRules {
            NotificationService.scheduleReminderRule(rule)
        }
        guard let prefs = preferences.first else { return }
        if prefs.reflectionPromptEnabled {
            NotificationService.scheduleReflectionPrompt(minutesFromMidnight: prefs.reflectionPromptMinutes)
        } else {
            NotificationService.cancelReflectionPrompt()
        }
        if prefs.dailyMotivationEnabled {
            NotificationService.scheduleDailyMotivation(minutesFromMidnight: prefs.dailyMotivationMinutes)
        } else {
            NotificationService.cancelDailyMotivation()
        }
    }

    /// Shown for the whole session whenever `AppContainer` fell back to an in-memory store —
    /// otherwise that state looks exactly like a normal, empty app, and everything typed
    /// disappears without a trace the moment the app closes.
    private var fallbackStoreBanner: some View {
        Label {
            Text("Nothing you enter right now will be saved. Restart Cadence to try loading your data again.")
                .font(.caption)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warning)
    }

    private func makePreferences() -> Preferences {
        let record = Preferences()
        context.insert(record)
        try? context.save()
        return record
    }

    /// A second device creates its own record before iCloud delivers the first one, and every
    /// screen reads an arbitrary `.first` — so settings didn't sync and could flip. Both devices
    /// pick the same survivor, the oldest. Not while Settings or an undo holds a record.
    private func dedupePreferences() {
        guard preferences.count > 1, !navigator.showSettings, undo.pending == nil,
              let keep = preferences.min(by: { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) })
        else { return }
        for record in preferences where record !== keep { context.delete(record) }
        try? context.save()
    }

    private func applyWidgetCompletions() {
        TaskActions(context: context, undo: undo, session: focus, calendarService: calendarService,
                    preferences: preferences.first ?? Preferences())
            .applyWidgetCompletions()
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

private extension View {
    /// On iPad the screens are centred in a readable-width column rather than stretched edge to
    /// edge; 720 is a comfortable line length for the text-heavy Reflect screen. Phones are
    /// narrower than this, so it is a no-op there.
    func readableColumn() -> some View {
        frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .background(Theme.canvas.ignoresSafeArea())
    }
}
