import SwiftUI

/// Shown once after an update that adds features. People on a fresh install see the intro
/// tour instead, which marks this release as seen when it finishes.
struct WhatsNewView: View {
    /// Bump this (and edit `features`) when a release has something worth announcing. Not the
    /// marketing version, so a bug-fix build doesn't put the same screen up again.
    static let release = "capture-anywhere"

    let onDone: () -> Void

    private struct Feature: Identifiable {
        let icon: String
        let title: String
        let body: String
        var id: String { title }
    }

    // Claims are checked against the code: the intent only fills the capture box, Reminders is
    // read-only, rescheduling waits for Move, widget ticks are applied when the app next opens.
    private let features = [
        Feature(icon: "mic.circle", title: "Add from anywhere",
                body: "Say “Add to Cadence” to Siri, or use it from Shortcuts, Spotlight or the Action button. You still approve the plan before anything is saved."),
        Feature(icon: "checklist", title: "Bring in your reminders",
                body: "On the Schedule tab, pick open reminders to turn into tasks. Your reminders stay exactly as they are."),
        Feature(icon: "arrow.uturn.forward.circle", title: "New times for earlier work",
                body: "Tasks from an earlier day can get fresh slots in one go. Cadence suggests, and nothing moves until you tap Move."),
        Feature(icon: "checkmark.circle", title: "Tick off from the widget",
                body: "Tap the circle next to a task on the Today widget to mark it done without opening the app."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text("What's new in Cadence")
                        .font(.largeTitle.bold())
                        .frame(maxWidth: .infinity, alignment: .center)
                        .multilineTextAlignment(.center)
                        .padding(.top, 56)
                        .padding(.bottom, 8)

                    ForEach(features) { feature in
                        HStack(alignment: .top, spacing: 16) {
                            Image(systemName: feature.icon)
                                .font(.system(size: 28))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 40)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(feature.title)
                                    .font(.headline)
                                Text(feature.body)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 32)
            }

            Button(action: onDone) {
                Text("Continue")
                    .font(.headline)
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Theme.accent, in: Capsule())
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, 16)
        }
        .background(Theme.canvas.ignoresSafeArea())
    }
}
