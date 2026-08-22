import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Bindable var preferences: Preferences
    let sync: SyncService

    @State private var apiKey = ""
    @State private var keySaved = false

    var body: some View {
        NavigationStack {
            Form {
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
                    ForEach(DashboardModule.allCases) { module in
                        Toggle(module.label, isOn: Binding(
                            get: { !preferences.hiddenModules.contains(module.rawValue) },
                            set: { preferences.setModule(module, visible: $0) }
                        ))
                    }
                } header: {
                    Text("Today dashboard")
                } footer: {
                    Text("Choose which modules appear on Today.")
                }

                Section {
                    Toggle("Use the AI layer", isOn: $preferences.aiEnabled)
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
                        Label("Key stored in this device's Keychain", systemImage: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if preferences.aiEnabled {
                        // Without this, the AI switch reads as on while nothing happens.
                        Label("No key saved — the AI layer is off until you add one", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Intelligence")
                } footer: {
                    Text("Without a key, Cadence still parses dates, durations and priorities on device — capture and scheduling work offline.")
                }

                Section {
                    Toggle("Send today's reflection to the AI", isOn: $preferences.shareReflectionsWithAI)
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("""
                    Stored on this device only: tasks, focus sessions, reflections, habits and preferences.

                    Your reflection history never leaves this device. Trends across days — completion rates, \
                    estimate accuracy, recurring themes — are counted here on the phone, and only those short \
                    summaries are sent, never the entries they came from.

                    Sent to DeepSeek when the AI layer is on: the text you type into quick capture, plus the \
                    current date. Today's journal entry is sent only while the switch above is on, and only \
                    when you tap Analyze.

                    Calendar access is read-only. Cadence never creates, edits or deletes calendar events.
                    """)
                }

                SyncSection(sync: sync)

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
            .onChange(of: preferences.notificationsEnabled) { _, _ in persist() }
            .onChange(of: preferences.hiddenModules) { _, _ in persist() }
            .onChange(of: preferences.dashboardModuleOrder) { _, _ in persist() }
            .onDisappear { persist() }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        persist()
                        dismiss()
                    }
                }
            }
        }
    }

    private func persist() {
        try? context.save()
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
