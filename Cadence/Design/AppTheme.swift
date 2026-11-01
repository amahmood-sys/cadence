import SwiftUI
import UIKit

/// One theme's full set of semantic colors, each resolving per light/dark appearance. Every
/// theme comes from the same OKLCH lightness and chroma with only the hue changed, so contrast
/// holds across all of them: accent L 0.50 in light mode (white text passes AA on it), L 0.78 in
/// dark mode (dark text on it). Dark canvas is pure black in every theme.
struct ThemePalette {
    let accent: Color
    /// Text and icons drawn on top of `accent`.
    let onAccent: Color
    let secondary: Color
    let warning: Color
    let canvas: Color
    let surface: Color

    init(accent: (String, String), onAccentDark: String, secondary: (String, String), canvasLight: String, surfaceDark: String) {
        self.accent = .dynamic(light: accent.0, dark: accent.1)
        onAccent = .dynamic(light: "FFFFFF", dark: onAccentDark)
        self.secondary = .dynamic(light: secondary.0, dark: secondary.1)
        // Muted and warm in every theme; never alarm red. Fixed, so white text always reads on it.
        warning = Color(hex: "AF6340")
        canvas = .dynamic(light: canvasLight, dark: "000000")
        surface = .dynamic(light: "FFFFFF", dark: surfaceDark)
    }
}

extension Color {
    /// Builds a `Color` that resolves to different RGB values in light vs. dark mode, for
    /// theme backgrounds that need to track the system appearance without being tied to a
    /// fixed system color.
    static func dynamic(light: String, dark: String) -> Color {
        Color(UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(Color(hex: dark)) : UIColor(Color(hex: light))
        })
    }
}

enum AppTheme: String, CaseIterable, Identifiable, Codable, Equatable {
    case slate
    case ocean
    case sunset
    case forest
    case rose
    case midnight
    case mono

    var id: String { rawValue }

    // Raw values are what's stored in Preferences, so they stay as-is even where the
    // displayed name changed.
    var displayName: String {
        switch self {
        case .slate: "Slate"
        case .ocean: "Ocean"
        case .sunset: "Ember"
        case .forest: "Sage"
        case .rose: "Rose"
        case .midnight: "Indigo"
        case .mono: "Graphite"
        }
    }

    var palette: ThemePalette {
        switch self {
        case .slate:
            ThemePalette(accent: ("386695", "8BBCEF"), onAccentDark: "06121F", secondary: ("6E89A6", "85A2BF"), canvasLight: "F5F7F9", surfaceDark: "181B1E")
        case .ocean:
            ThemePalette(accent: ("046F87", "71C5DF"), onAccentDark: "01151B", secondary: ("618E9D", "79A7B6"), canvasLight: "F4F7F9", surfaceDark: "171C1D")
        case .sunset:
            ThemePalette(accent: ("964A2F", "F49F81"), onAccentDark: "200B05", secondary: ("A97968", "C39180"), canvasLight: "F9F6F5", surfaceDark: "1E1918")
        case .forest:
            ThemePalette(accent: ("3A714F", "8EC7A1"), onAccentDark: "07150C", secondary: ("708F7A", "87A892"), canvasLight: "F5F8F5", surfaceDark: "181C19")
        case .rose:
            ThemePalette(accent: ("894D6A", "E4A0BF"), onAccentDark: "1C0B14", secondary: ("A0798B", "B991A3"), canvasLight: "F9F6F7", surfaceDark: "1E191B")
        case .midnight:
            ThemePalette(accent: ("535D9C", "A4B3F8"), onAccentDark: "0D1021", secondary: ("7B84AB", "939CC4"), canvasLight: "F6F7F9", surfaceDark: "191A1E")
        case .mono:
            ThemePalette(accent: ("636363", "B7B7B7"), onAccentDark: "121212", secondary: ("868686", "9E9E9E"), canvasLight: "F7F7F7", surfaceDark: "1B1B1B")
        }
    }
}

/// Bridges the persisted theme choice (stored on `Preferences`, synced like everything else)
/// to `Theme`'s static color lookups. `Theme.accent` etc. read `ThemeManager.shared` under the
/// hood, so any SwiftUI view that reads them during `body` gets Observation tracking on theme
/// changes for free — no call sites elsewhere had to change.
@Observable
final class ThemeManager {
    static let shared = ThemeManager()

    var selected: AppTheme = .slate

    private init() {}
}
