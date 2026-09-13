import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(CalendarService.self) private var calendarService
    @Bindable var preferences: Preferences
    @Query(sort: \ReminderRule.createdAt, order: .reverse) private var reminderRules: [ReminderRule]
    @Query private var tasks: [TaskItem]

    @State private var apiKey = ""
    @State private var keySaved = false

    // This needs to be the exact same address entered as the Privacy Policy URL in App Store
    // Connect (5.1.1(i) requires both, and requires them to match). Served from docs/ on the
    // repo's default branch via GitHub Pages.
    static let privacyPolicyURL = URL(string: "https://amahmood-sys.github.io/cadence/")!
    @State private var showReminderComposer = false

    var body: some View {
        NavigationStack {
            Form {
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
                    Stepper(
                        "Start at \(timeLabel(preferences.workdayStartMinutes))",
                        value: $preferences.workdayStartMinutes,
                        in: 4 * 60...12 * 60,
                        step: 30
                    )
                    Stepper(
                        "End at \(timeLabel(preferences.workdayEndMinutes))",
                        value: $preferences.workdayEndMinutes,
                        in: 13 * 60...24 * 60,
                        step: 30
                    )
                    Stepper(
                        "Aim for \(preferences.minimumBreakMinutes) min between blocks",
                        value: $preferences.minimumBreakMinutes,
                        in: 0...60,
                        step: 5
                    )
                }

                Section {
                    Toggle("Use the AI layer", isOn: $preferences.aiEnabled)

                    if preferences.aiEnabled {
                        switch OnDeviceModel.availability {
                        case .available:
                            Label("Apple's on-device model is active — nothing leaves this device", systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        case .unavailable(let reason):
                            Label(reason, systemImage: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    SecureField("DeepSeek API key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        Button("Save key") {
                            APIKeyStore.save(apiKey)
                            apiKey = ""
                            keySaved = true
                        }
                        .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
                        Spacer()
                        if APIKeyStore.hasKey {
                            Button("Remove", role: .destructive) {
                                APIKeyStore.clear()
                                keySaved = false
                            }
                        }
                    }
                    if keySaved || APIKeyStore.hasKey {
                        Label("Key stored in this device's Keychain — used as a fallback when the on-device model can't answer", systemImage: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Intelligence")
                } footer: {
                    Text("Cadence tries Apple's on-device model first, wherever it's available, at no cost and with nothing sent anywhere. A DeepSeek key is an optional fallback for older hardware. With neither, Cadence still parses dates, durations and priorities on device — capture and scheduling always work offline.")
                }

                Section {
                    Toggle("Send today's reflection to the AI", isOn: $preferences.shareReflectionsWithAI)
                    Toggle("Add scheduled tasks to your calendar", isOn: $preferences.calendarSyncEnabled)
                        .onChange(of: preferences.calendarSyncEnabled) { _, enabled in
                            if enabled {
                                Task { await syncAllScheduledTasks() }
                            } else {
                                removeAllSyncedEvents()
                            }
                        }
                    // A write failure here used to fail silently — this is the same kind of
                    // "say so instead" fix as the missing-API-key label above.
                    if preferences.calendarSyncEnabled, let error = calendarService.lastWriteError {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    // App Store Connect requires this same URL in the app's metadata — 5.1.1(i)
                    // wants it linked here too, not just hosted somewhere.
                    Link("Privacy Policy", destination: Self.privacyPolicyURL)
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("""
                    Stored on this device and synced through your private iCloud account: tasks, focus \
                    sessions, reflections, habits and preferences — visible only to you, never to Cadence \
                    or anyone else.

                    Your reflection history never leaves this device except through that private sync. \
                    Trends across days — completion rates, estimate accuracy, recurring themes — are \
                    counted here on the phone, and only those short summaries are sent to the AI, never \
                    the entries they came from.

                    Sent to DeepSeek when the AI layer is on: the text you type into quick capture, plus the \
                    current date. Today's journal entry is sent only while the switch above is on, and only \
                    when you tap Analyze.

                    Calendar reading is always read-only, used only to avoid double-booking scheduled tasks — \
                    Cadence never edits or deletes an event it didn't create.

                    Turning on "Add scheduled tasks to your calendar" above creates a separate "Cadence" \
                    calendar and writes a matching event there whenever a task gets a time — never into your \
                    personal or work calendars. Turning it off removes every event Cadence created.
                    """)
                }

                CloudSyncSection()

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
                } footer: {
                    Text("A quote at an unpredictable time during the window you set, once a day.")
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
                } footer: {
                    Text("Describe what you want in your own words and the AI turns it into a schedule.")
                }
            }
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

    private func persist() {
        try? context.save()
    }

    /// Turning sync off should actually mean off — leaves nothing behind for a person to have
    /// to clean out of their calendar by hand.
    private func removeAllSyncedEvents() {
        for task in tasks where task.calendarEventID != nil {
            calendarService.removeEvent(for: task)
            task.calendarEventID = nil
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
