import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var preferences: [Preferences]
    @State private var selection: Destination = .today
    @State private var calendarService = CalendarService()
    @State private var sync = SyncService()
    @State private var undo = UndoCenter()
    @State private var focus = FocusSessionController()
    @State private var navigator = Navigator()
    @State private var showFocusScreen = false
    @State private var capture = CaptureModel()
    @State private var showCapture = false

    // Drives phase advancement from the root, so a session keeps moving when its screen is closed.
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    enum Destination: Hashable {
        case today, plan, focus, reflect
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: "sun.max", value: Destination.today) {
                TodayView()
            }
            Tab("Plan", systemImage: "calendar", value: Destination.plan) {
                PlanView()
            }
            Tab("Focus", systemImage: "timer", value: Destination.focus) {
                FocusHomeView()
            }
            Tab("Reflect", systemImage: "moon.stars", value: Destination.reflect) {
                ReflectView()
            }
        }
        // An overlay, not a safe-area inset — an inset here sits on top of the tab bar
        // and makes the tabs untappable.
        .overlay(alignment: .bottom) {
            if focus.isActive && !showFocusScreen {
                FocusMiniBar { showFocusScreen = true }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 130)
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
        .animation(.snappy(duration: 0.25), value: focus.isActive)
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
            SettingsView(preferences: preferences.first ?? makePreferences(), sync: sync)
        }
        .fullScreenCover(isPresented: $showFocusScreen) {
            if let task = focus.task {
                FocusSessionView(task: task)
            }
        }
        // These must stay outside every presentation modifier above. A sheet or cover is
        // hosted by the modifier it is attached to, so anything injected *after* that
        // modifier never reaches the presented view — and a missing @Environment object is
        // a hard trap, not a warning.
        .environment(calendarService)
        .environment(sync)
        .environment(undo)
        .environment(focus)
        .environment(navigator)
        // Phases keep elapsing while the app is suspended, so catch up on the way back in.
        .onReceive(tick) { _ in focus.advanceIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            focus.advanceIfNeeded()
            // Pull in whatever the other device wrote while this one was closed.
            guard sync.isConfigured else { return }
            sync.sync(context: context)
            WidgetBridge.refresh(context: context)
        }
        .task {
            ensurePreferences()
            await NotificationService.requestAuthorization()
            await calendarService.requestAccess()
            calendarService.refresh(from: Date())
            // scenePhase's onChange does not fire for the very first launch, so a cold
            // start was never syncing until the app was backgrounded and foregrounded once.
            if sync.isConfigured {
                sync.sync(context: context)
            }
            WidgetBridge.refresh(context: context)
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
}
