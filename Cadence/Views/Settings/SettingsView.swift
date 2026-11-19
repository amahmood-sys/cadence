import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(CalendarService.self) private var calendarService
    @Bindable var preferences: Preferences
    @Query(sort: \ReminderRule.createdAt, order: .reverse) private var reminderRules: [ReminderRule]
    @Query private var tasks: [TaskItem]

    // This needs to be the exact same address entered as the Privacy Policy URL in App Store
    // Connect (5.1.1(i) requires both, and requires them to match). Served from docs/ on the
    // repo's default branch via GitHub Pages.
    static let privacyPolicyURL = URL(string: "https://amahmood-sys.github.io/cadence/")!
    static let feedbackURL = URL(string: "https://github.com/amahmood-sys/cadence-feedback")!
    // Most App Store users have no GitHub account. Version in the subject so replies can tell
    // which build a report is about without asking.
    static let emailURL: URL = {
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = "cadence.taskplanner@outlook.com"
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        c.queryItems = [URLQueryItem(name: "subject", value: "Cadence \(version) feedback")]
        return c.url!
    }()
    @State private var showReminderComposer = false
    @AppStorage(SyncSettings.iCloudSyncKey) private var iCloudSyncEnabled = true

    var body: some View {
        NavigationStack {
            Form {
            Group {
                Section("Appearance") {
                    ThemePickerGrid(selection: Binding(
                        get: { preferences.theme },
                        set: { newValue in
                            preferences.theme = newValue
                            ThemeManager.shared.selected = newValue
                            persist()
                        }
                    ))
                    .padding(.vertical, 4)
                }

                Section("Working hours") {
                    DatePicker(
                        "Start",
                        selection: Binding(
                            get: { dateFrom(minutes: preferences.workdayStartMinutes) },
                            set: { preferences.workdayStartMinutes = min(max(minutesFrom(date: $0), 4 * 60), 12 * 60) }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                    DatePicker(
                        "End",
                        selection: Binding(
                            get: { dateFrom(minutes: preferences.workdayEndMinutes) },
                            set: { preferences.workdayEndMinutes = min(max(minutesFrom(date: $0), 13 * 60), 24 * 60) }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                    Picker("Gap between blocks", selection: $preferences.minimumBreakMinutes) {
                        ForEach(Array(stride(from: 0, through: 60, by: 5)), id: \.self) { minutes in
                            Text("\(minutes) min").tag(minutes)
                        }
                    }
                }

                Section("Notifications") {
                    Toggle("Task reminders", isOn: $preferences.notificationsEnabled)
                        .onChange(of: preferences.notificationsEnabled) { _, enabled in
                            if enabled {
                                Task { await NotificationService.requestAuthorization() }
                            }
                        }
                    // Its own stored flag: this was previously bound to notificationsEnabled,
                    // so the two switches fought over one value.
                    Toggle("Remind me to reflect", isOn: $preferences.reflectionPromptEnabled)
                        .onChange(of: preferences.reflectionPromptEnabled) { _, _ in
                            applyReflectionPrompt()
                        }

                    if preferences.reflectionPromptEnabled {
                        DatePicker(
                            "Remind me at",
                            selection: Binding(
                                get: { dateFrom(minutes: preferences.reflectionPromptMinutes) },
                                set: { preferences.reflectionPromptMinutes = minutesFrom(date: $0) }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                        .onChange(of: preferences.reflectionPromptMinutes) { _, _ in
                            applyReflectionPrompt()
                        }
                    }
                }

                Section("Intelligence & privacy") {
                    Toggle("Use on-device AI", isOn: $preferences.aiEnabled)
                        .disabled(!OnDeviceModel.isAvailable)
                    Toggle("Include reflections", isOn: $preferences.shareReflectionsWithAI)
                        .disabled(!preferences.aiEnabled)
                    NavigationLink("About on-device AI") { aboutAI }
                    Toggle("Show calendar events", isOn: $preferences.calendarEnabled)
                        .onChange(of: preferences.calendarEnabled) { _, enabled in
                            calendarService.isEnabled = enabled
                            if enabled {
                                Task {
                                    await calendarService.requestAccess()
                                    calendarService.refresh(from: Date())
                                }
                            } else {
                                // Writing into a calendar you've chosen to hide would leave events
                                // behind with no way to see or manage them from here.
                                preferences.calendarSyncEnabled = false
                                removeAllSyncedEvents()
                                calendarService.refresh(from: Date())
                            }
                        }
                    Toggle("Add tasks to your calendar", isOn: $preferences.calendarSyncEnabled)
                        .disabled(!preferences.calendarEnabled)
                        .onChange(of: preferences.calendarSyncEnabled) { _, enabled in
                            if enabled {
                                Task { await syncAllScheduledTasks() }
                            } else {
                                removeAllSyncedEvents()
                            }
                        }
                    // Also when only reading is on: with access denied the day just looks empty.
                    if preferences.calendarSyncEnabled || (preferences.calendarEnabled && !calendarService.authorized),
                       let error = calendarService.lastWriteError {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    // App Store Connect requires this same URL in the app's metadata — 5.1.1(i)
                    // wants it linked here too, not just hosted somewhere.
                    Link("Privacy Policy", destination: Self.privacyPolicyURL)
                }

                Section {
                    Toggle("iCloud sync", isOn: $iCloudSyncEnabled)
                } footer: {
                    Text("Takes effect after you restart Cadence.")
                }

                // Status only when sync is actually on — showing "iCloud sync is on" right next
                // to a toggle switched off would contradict it.
                if iCloudSyncEnabled {
                    CloudSyncSection()
                }

                Section {
                    Toggle("Strict mode", isOn: $preferences.focusStrictMode)
                } header: {
                    Text("Focus Recording")
                } footer: {
                    Text("In a recorded session, any touch other than Hold to end stops the session and deletes the recording.")
                }

                Section {
                    NavigationLink("Quotes and reminders") { quotesAndReminders }
                }

                Section {
                    Link("Email us", destination: Self.emailURL)
                    Link("Send feedback on GitHub", destination: Self.feedbackURL)
                }
                        }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.canvas)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                // Defends against being handed a detached Preferences: editing an object that
                // was never inserted writes to nothing at all.
                if preferences.modelContext == nil {
                    context.insert(preferences)
                }
            }
            // Every control here mutates the model directly, so persist on any change rather
            // than trusting an autosave that a termination can beat.
            .onChange(of: preferences.workdayStartMinutes) { _, _ in persist() }
            .onChange(of: preferences.workdayEndMinutes) { _, _ in persist() }
            .onChange(of: preferences.minimumBreakMinutes) { _, _ in persist() }
            .onChange(of: preferences.aiEnabled) { _, _ in persist() }
            .onChange(of: preferences.shareReflectionsWithAI) { _, _ in persist() }
            .onChange(of: preferences.calendarSyncEnabled) { _, _ in persist() }
            .onChange(of: preferences.notificationsEnabled) { _, _ in persist() }
            .onChange(of: preferences.focusStrictMode) { _, _ in persist() }
            .onDisappear { persist() }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        persist()
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showReminderComposer) {
                ReminderComposerView()
            }
        }
    }

    private var quotesAndReminders: some View {
        Form {
            Group {
                Section {
                    Toggle("Daily motivation", isOn: $preferences.dailyMotivationEnabled)
                        .onChange(of: preferences.dailyMotivationEnabled) { _, _ in
                            applyDailyMotivation()
                        }
                    if preferences.dailyMotivationEnabled {
                        DatePicker(
                            "Send at",
                            selection: Binding(
                                get: { dateFrom(minutes: preferences.dailyMotivationMinutes) },
                                set: { preferences.dailyMotivationMinutes = minutesFrom(date: $0) }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                        .onChange(of: preferences.dailyMotivationMinutes) { _, _ in
                            applyDailyMotivation()
                        }
                    }

                    Toggle("Random quotes", isOn: $preferences.randomQuoteNotificationsEnabled)
                        .onChange(of: preferences.randomQuoteNotificationsEnabled) { _, _ in
                            applyRandomQuotes()
                        }
                    if preferences.randomQuoteNotificationsEnabled {
                        DatePicker(
                            "From",
                            selection: Binding(
                                get: { dateFrom(minutes: preferences.randomQuoteWindowStartMinutes) },
                                set: { preferences.randomQuoteWindowStartMinutes = minutesFrom(date: $0) }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                        .onChange(of: preferences.randomQuoteWindowStartMinutes) { _, _ in
                            applyRandomQuotes()
                        }
                        DatePicker(
                            "To",
                            selection: Binding(
                                get: { dateFrom(minutes: preferences.randomQuoteWindowEndMinutes) },
                                set: { preferences.randomQuoteWindowEndMinutes = minutesFrom(date: $0) }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                        .onChange(of: preferences.randomQuoteWindowEndMinutes) { _, _ in
                            applyRandomQuotes()
                        }
                    }
                } header: {
                    Text("Quotes")
                }

                Section {
                    ForEach(reminderRules) { rule in
                        VStack(alignment: .leading, spacing: 2) {
                            Toggle(rule.title, isOn: Binding(
                                get: { rule.isEnabled },
                                set: { newValue in
                                    rule.isEnabled = newValue
                                    try? context.save()
                                    NotificationService.scheduleReminderRule(rule)
                                }
                            ))
                            Text(rule.repeatPattern == .random ? rule.windowLabel : rule.timeLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onDelete(perform: deleteReminderRules)

                    Button("Add a custom reminder") {
                        showReminderComposer = true
                    }
                } header: {
                    Text("Custom reminders")
                }

                    }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.canvas)
        .navigationTitle("Quotes and reminders")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The explanations that used to sit under the toggles on the main screen, one level down.
    private var aboutAI: some View {
        Form {
            Group {
            Section {
                switch OnDeviceModel.availability {
                case .available:
                    Label(preferences.aiEnabled ? "Active. Nothing leaves this device." : "Available. Switched off.", systemImage: "checkmark.circle")
                case .unavailable(let reason):
                    Label(reason, systemImage: "info.circle")
                }
            }
            Section {
                Text("Cadence uses Apple's on-device model when your device has it. It runs privately and for free. Without it, capture still works fully offline.")
                Text("Tasks, reflections and preferences stay on this device. Reflections are only read when you tap Read my day, and only short trend summaries factor into later days.")
                Text("Calendar access is read-only, except for a separate Cadence calendar this app creates for tasks you add. Your personal calendars are never touched.")
            }
            .font(.subheadline)
                    }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.canvas)
        .navigationTitle("About on-device AI")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func persist() {
        try? context.save()
    }

    /// Turning sync off should actually mean off — leaves nothing behind for a person to have
    /// to clean out of their calendar by hand.
    private func removeAllSyncedEvents() {
        for task in tasks where task.calendarEventID != nil {
            if calendarService.removeEvent(for: task) { task.calendarEventID = nil }
        }
        persist()
    }

    /// Turning sync on only wired up *future* schedule changes — a task scheduled before the
    /// toggle was flipped never got an event, since nothing re-checks past tasks on its own.
    /// This catches every currently-scheduled, still-open task up at once.
    private func syncAllScheduledTasks() async {
        await calendarService.requestAccess()
        for task in tasks where task.status.isOpen && task.scheduledStart != nil && task.scheduledEnd != nil {
            task.calendarEventID = calendarService.syncEvent(for: task)
        }
        persist()
    }

    /// Re-registers the notification whenever the switch or the time changes; a stale one
    /// would keep firing at the old hour.
    private func applyReflectionPrompt() {
        if preferences.reflectionPromptEnabled {
            Task { await NotificationService.requestAuthorization() }
            NotificationService.scheduleReflectionPrompt(
                minutesFromMidnight: preferences.reflectionPromptMinutes
            )
        } else {
            NotificationService.cancelReflectionPrompt()
        }
        persist()
    }

    private func applyDailyMotivation() {
        if preferences.dailyMotivationEnabled {
            Task { await NotificationService.requestAuthorization() }
            NotificationService.scheduleDailyMotivation(minutesFromMidnight: preferences.dailyMotivationMinutes)
        } else {
            NotificationService.cancelDailyMotivation()
        }
        persist()
    }

    private func applyRandomQuotes() {
        if preferences.randomQuoteNotificationsEnabled {
            Task { await NotificationService.requestAuthorization() }
            NotificationService.scheduleRandomQuoteNotifications(
                windowStartMinutes: preferences.randomQuoteWindowStartMinutes,
                windowEndMinutes: preferences.randomQuoteWindowEndMinutes
            )
        } else {
            NotificationService.cancelRandomQuoteNotifications()
        }
        persist()
    }

    private func deleteReminderRules(at offsets: IndexSet) {
        for index in offsets {
            let rule = reminderRules[index]
            NotificationService.cancelReminderRule(rule)
            context.delete(rule)
        }
        persist()
    }

    private func dateFrom(minutes: Int) -> Date {
        Calendar.current.date(
            from: DateComponents(hour: minutes / 60, minute: minutes % 60)
        ) ?? Date()
    }

    private func minutesFrom(date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 21) * 60 + (parts.minute ?? 0)
    }

    private func timeLabel(_ minutes: Int) -> String {
        var components = DateComponents()
        components.hour = minutes / 60
        components.minute = minutes % 60
        let date = Calendar.current.date(from: components) ?? Date()
        return Format.clock(date)
    }
}
