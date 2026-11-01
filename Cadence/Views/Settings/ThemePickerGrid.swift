import SwiftUI

/// A grid of theme swatches for picking `Preferences.theme`, each showing the theme's accent.
struct ThemePickerGrid: View {
    @Binding var selection: AppTheme

    private let columns = [GridItem(.adaptive(minimum: 64, maximum: 80), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(AppTheme.allCases) { theme in
                Button {
                    selection = theme
                } label: {
                    VStack(spacing: 6) {
                        ThemeSwatch(theme: theme, isSelected: selection == theme)
                        Text(theme.displayName)
                            .font(.caption)
                            .fontWeight(selection == theme ? .semibold : .regular)
                            .foregroundStyle(.primary)
                            // One line, so a longer name doesn't push its swatch out of row.
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct ThemeSwatch: View {
    let theme: AppTheme
    let isSelected: Bool

    var body: some View {
        Circle()
            .fill(theme.palette.accent)
            .frame(width: 32, height: 32)
            .padding(4)
            .overlay(Circle().strokeBorder(isSelected ? Color.primary : .clear, lineWidth: 2))
            .frame(width: 44, height: 44)
            .accessibilityLabel(theme.displayName)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
