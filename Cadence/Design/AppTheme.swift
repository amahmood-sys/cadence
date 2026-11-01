import SwiftUI
import UIKit

/// One theme's full set of semantic colors, each resolving per light/dark appearance. Every
/// theme comes from the same OKLCH lightness and chroma with only the hue changed, so contrast
/// holds across all of them: accent L 0.50 in light mode (white text passes AA on it), L 0.78 in
/// dark mode (dark text on it). Backgrounds carry the same hue at low chroma, so the whole app
/// takes on the theme, not just its buttons.
struct ThemePalette {
    let accent: Color
    /// Text and icons drawn on top of `accent`.
    let onAccent: Color
    let secondary: Color
    let warning: Color
    let canvas: Color
    let surface: Color
    /// Pills and fills sitting on `surface` (e.g. buttons in a sheet).
    let control: Color

    init(accent: (String, String), onAccentDark: String, secondary: (String, String),
         canvas: (String, String), surface: (String, String), controlDark: String) {
        self.accent = .dynamic(light: accent.0, dark: accent.1)
        onAccent = .dynamic(light: "FFFFFF", dark: onAccentDark)
        self.secondary = .dynamic(light: secondary.0, dark: secondary.1)
        // Muted and warm in every theme; never alarm red. Fixed, so white text always reads on it.
        warning = Color(hex: "AF6340")
        self.canvas = .dynamic(light: canvas.0, dark: canvas.1)
        self.surface = .dynamic(light: surface.0, dark: surface.1)
        control = .dynamic(light: canvas.0, dark: controlDark)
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
    case ink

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
        case .ink: "Black & White"
        }
    }

    var palette: ThemePalette {
        switch self {
        case .slate:
            ThemePalette(accent: ("386695", "8BBCEF"), onAccentDark: "06121F", secondary: ("6E89A6", "85A2BF"), canvas: ("E7F1FC", "060E16"), surface: ("F9FCFF", "121D28"), controlDark: "222F3C")
        case .ocean:
            ThemePalette(accent: ("046F87", "71C5DF"), onAccentDark: "01151B", secondary: ("618E9D", "79A7B6"), canvas: ("E4F3F9", "030F14"), surface: ("F8FDFF", "0D1F24"), controlDark: "1C3138")
        case .sunset:
            ThemePalette(accent: ("964A2F", "F49F81"), onAccentDark: "200B05", secondary: ("A97968", "C39180"), canvas: ("FCECE7", "150A06"), surface: ("FFFAF9", "261812"), controlDark: "3B2922")
        case .forest:
            ThemePalette(accent: ("3A714F", "8EC7A1"), onAccentDark: "07150C", secondary: ("708F7A", "87A892"), canvas: ("E7F4EB", "061009"), surface: ("F9FDFA", "121F16"), controlDark: "223227")
        case .rose:
            ThemePalette(accent: ("894D6A", "E4A0BF"), onAccentDark: "1C0B14", secondary: ("A0798B", "B991A3"), canvas: ("FAEBF2", "14090F"), surface: ("FFFAFC", "25171D"), controlDark: "3A2830")
        case .midnight:
            ThemePalette(accent: ("535D9C", "A4B3F8"), onAccentDark: "0D1021", secondary: ("7B84AB", "939CC4"), canvas: ("ECEFFD", "0A0C17"), surface: ("FAFCFF", "181B28"), controlDark: "292D3D")
        case .ink:
            // Pure black and white, no tint: black on white in light mode, white on black in dark.
            ThemePalette(accent: ("000000", "FFFFFF"), onAccentDark: "000000", secondary: ("6E6E6E", "A0A0A0"), canvas: ("FFFFFF", "000000"), surface: ("F2F2F2", "141414"), controlDark: "2A2A2A")
        case .mono:
            ThemePalette(accent: ("636363", "B7B7B7"), onAccentDark: "121212", secondary: ("868686", "9E9E9E"), canvas: ("F0F0F0", "0D0D0D"), surface: ("FCFCFC", "1C1C1C"), controlDark: "2E2E2E")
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
