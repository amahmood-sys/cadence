import SwiftUI
import SwiftData

/// Floating add button. Sits above the tab bar as an overlay so it never intercepts taps
/// meant for the tabs — an earlier version used `safeAreaInset`, which covered them.
struct CaptureButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 60, height: 60)
                .background(Theme.accent, in: Circle())
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add a task")
        .padding(.trailing, 20)
        // Sits just above the floating tab bar. This offset is measured against the device,
        // not guessed — the overlay honours the home-indicator safe area but not the tab
        // bar, so the remaining clearance has to be set by hand.
        .padding(.bottom, 58)
    }
}

/// One sheet for the whole capture flow: type, then the same sheet becomes the proposal to
/// approve. Avoids stacking a second sheet on top of the first.
struct CaptureSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(CalendarService.self) private var calendarService
    @Environment(\.dismiss) private var dismiss
    @Query private var preferenceRecords: [Preferences]

    @Bindable var capture: CaptureModel
    @FocusState private var focused: Bool

    private var preferences: Preferences { preferenceRecords.first ?? Preferences() }

    var body: some View {
        Group {
            if let presented = capture.proposal {
                ProposalSheet(
                    proposal: Binding(
                        get: { capture.proposal ?? presented },
                        set: { capture.proposal = $0 }
                    ),
                    onApprove: {
                        capture.approve(
                            context: context,
                            notificationsEnabled: preferences.notificationsEnabled,
                            calendarService: calendarService,
                            calendarSyncEnabled: preferences.calendarSyncEnabled
                        )
                        dismiss()
                    },
                    onReject: {
                        capture.reset()
                        dismiss()
                    },
                    onDurationChange: { capture.rescheduleForEditedDuration($0) }
                )
            } else {
                input
            }
        }
        .fontDesign(.rounded)
        .presentationBackground(Theme.sheet)
        .presentationCornerRadius(Self.headerInset + 22)
    }

    /// The header's own inset from the sheet edge. The sheet's corner radius is this plus the
    /// pill's radius (44 / 2), so the pills' rounded ends run concentric with the sheet corners.
    private static let headerInset: CGFloat = 12

    private var input: some View {
        VStack(alignment: .leading, spacing: 16) {
            // A plain header rather than a navigation bar: toolbar buttons sit at a fixed system
            // inset that can't be brought in close to the corners.
            ZStack {
                Text("Add a task")
                    .font(.headline)
                HStack {
                    Button {
                        capture.reset()
                        dismiss()
                    } label: {
                        pill("Cancel")
                    }
                    Spacer()
                    if capture.isThinking {
                        ProgressView().controlSize(.small)
                            .frame(minWidth: 44, minHeight: 44)
                    } else {
                        Button(action: submit) {
                            pill("Add").fontWeight(.semibold)
                        }
                        .disabled(!capture.canSubmit)
                    }
                }
                .tint(.primary)
            }
            .padding([.horizontal, .top], Self.headerInset)

            VStack(alignment: .leading, spacing: 16) {
                // Deliberately single-line (no `axis: .vertical`). A vertical-axis field makes
                // Return insert a newline and never fires onSubmit; this way Return is a
                // send key, which is what a capture box should do.
                TextField("What do you need to do?", text: $capture.input)
                    .font(.title.weight(.bold))
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .submitLabel(.go)
                    .onSubmit(submit)

                Text("Try “make an app tomorrow” or “gym Monday at 6”.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, Theme.gutter)

            Spacer()
        }
        .background(Theme.sheet)
        .presentationDetents([.height(220), .medium])
        .task {
            if capture.submitOnAppear {
                capture.submitOnAppear = false
                submit()
                return
            }
            // Straight into typing — the point of the button is speed.
            focused = true
        }
    }

    /// Replaces the default glass pill, which disappears against `Theme.sheet`. The label keeps
    /// the button's own tint, so a disabled Add still greys out.
    private func pill(_ title: String) -> some View {
        Text(title)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Theme.sheetControl, in: Capsule())
    }

    private func submit() {
        guard capture.canSubmit else { return }
        focused = false
        Task {
            await capture.submit(
                context: context,
                calendarEvents: calendarService.events,
                preferences: preferences
            )
        }
    }
}

extension View {
    /// Dismisses whichever field currently holds focus. Used by screens with several text
    /// fields, where a single FocusState flag cannot express "whatever is active".
    ///
    /// Sits behind the content instead of running as a simultaneous gesture. As a simultaneous
    /// gesture it fired for *every* tap, including taps inside a field — so the first tap of a
    /// double-tap resigned first responder and selecting a word or Select All was impossible.
    /// Behind the content, a tap on a field reaches the field and only empty space gets here.
    func dismissKeyboardOnTap() -> some View {
        background(
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder),
                        to: nil, from: nil, for: nil
                    )
                }
        )
    }
}
