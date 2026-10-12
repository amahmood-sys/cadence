import SwiftUI

/// Shared UI state for chrome that appears on more than one tab, so each screen can raise
/// Settings without owning its own copy of the sheet.
@Observable
final class Navigator {
    var showSettings = false
    var showFocusScreen = false
}

/// This is a plain View, not a `ToolbarContent`. Toolbar content structs do not reliably
/// inherit the environment, and a missing object there is a hard trap, not a warning.
struct SettingsButton: View {
    // Optional on purpose — if the object is ever absent the button no-ops instead of
    // crashing the app.
    @Environment(Navigator.self) private var navigator: Navigator?

    var body: some View {
        Button {
            navigator?.showSettings = true
        } label: {
            Image(systemName: "line.3.horizontal")
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(Color(.secondarySystemFill), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Settings")
    }
}
