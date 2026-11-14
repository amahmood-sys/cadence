import SwiftUI

/// Shown once after an update that adds features. People on a fresh install see the intro
/// tour instead, which marks this release as seen when it finishes.
struct WhatsNewView: View {
    /// Bump this (and edit `features`) when a release has something worth announcing. Not the
    /// marketing version, so a bug-fix build doesn't put the same screen up again.
    static let release = "focus-recording"

    let onDone: () -> Void

    private struct Feature: Identifiable {
        let icon: String
        let title: String
        let body: String
        var id: String { title }
    }

    // Claims are checked against the code: clips are written to the device only, Photos access
    // is add-only, unsaved clips are swept after 24 hours.
    private let features = [
        Feature(icon: "video.circle", title: "Focus Recording",
                body: "Turn on “Record this session” to make a timelapse of a focus block from the front camera. A 25-minute block plays back in about 25 seconds."),
        Feature(icon: "hand.raised", title: "Hold to end",
                body: "While recording, the screen ignores taps so you can stay put. Hold the button for two seconds to finish, or try Strict mode in Settings."),
        Feature(icon: "lock.shield", title: "Clips stay on your device",
                body: "Nothing is uploaded. Save a clip to Photos or share it yourself. Clips you don't save are deleted after 24 hours."),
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
