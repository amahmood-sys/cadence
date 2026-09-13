import SwiftUI

/// A grid of theme swatches for picking `Preferences.theme`. Each swatch previews the theme's
/// accent/secondary/warning colors so the choice is visible before it's applied.
struct ThemePickerGrid: View {
    @Binding var selection: AppTheme

    private let columns = [GridItem(.adaptive(minimum: 84, maximum: 100), spacing: 12)]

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
        ZStack {
            Circle()
                .fill(theme.palette.canvas)
            ForEach(Array(theme.swatchColors.enumerated()), id: \.offset) { index, color in
                Circle()
                    .fill(color)
                    .frame(width: 20, height: 20)
                    .offset(wedgeOffset(index))
            }
            if isSelected {
                Circle()
                    .stroke(.primary, lineWidth: 2)
                    .padding(-3)
            }
        }
        .frame(width: 56, height: 56)
        .overlay(alignment: .bottomTrailing) {
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.white, .primary)
                    .background(Circle().fill(.background))
                    .offset(x: 2, y: 2)
            }
        }
    }

    /// Arranges the three preview dots in a small triangle inside the swatch circle.
    private func wedgeOffset(_ index: Int) -> CGSize {
        switch index {
        case 0: CGSize(width: -8, height: -6)
        case 1: CGSize(width: 8, height: -6)
        default: CGSize(width: 0, height: 10)
        }
    }
}
