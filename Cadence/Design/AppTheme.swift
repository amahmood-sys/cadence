import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// One theme's full set of semantic colors. `canvas`/`surface` are dynamic (light+dark), while
/// `accent`/`secondary`/`warning` stay constant across appearance since they're chosen to read
/// well on both.
struct ThemePalette {
    let accent: Color
    let secondary: Color
    let warning: Color
    let canvas: Color
    let surface: Color
}

extension Color {
    /// Builds a `Color` that resolves to different RGB values in light vs. dark mode, for
    /// theme backgrounds that need to track the system appearance without being tied to a
    /// fixed system color.
    static func dynamic(light: String, dark: String) -> Color {
        #if canImport(UIKit)
        return Color(UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(Color(hex: dark)) : UIColor(Color(hex: light))
        })
        #elseif canImport(AppKit)
        return Color(NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(Color(hex: isDark ? dark : light))
        })
        #endif
    }

    /// The system's grouped-background colors, cross-platform. Mirrors `.systemGroupedBackground`
    /// / `.secondarySystemGroupedBackground` on iOS, since AppKit has no direct equivalent name.
    static var platformCanvas: Color {
        #if canImport(UIKit)
        Color(.systemGroupedBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    static var platformSurface: Color {
        #if canImport(UIKit)
        Color(.secondarySystemGroupedBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .controlBackgroundColor)
        #endif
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

    var displayName: String {
        switch self {
        case .slate: "Slate"
        case .ocean: "Ocean"
        case .sunset: "Sunset"
        case .forest: "Forest"
        case .rose: "Rose"
        case .midnight: "Midnight"
        case .mono: "Mono"
        }
    }

    /// Shown next to the name in the picker, e.g. "muted & earthy".
    var subtitle: String {
        switch self {
        case .slate: "The original — muted and earthy"
        case .ocean: "Cool blues and teal"
        case .sunset: "Warm coral and gold"
        case .forest: "Deep greens, grounded"
        case .rose: "Soft plum and blush"
        case .midnight: "Moody indigo, dark-forward"
        case .mono: "Grayscale, minimal"
        }
    }

    var palette: ThemePalette {
        switch self {
        case .slate:
            // Unchanged from before multiple themes existed — the exact original look.
            ThemePalette(
                accent: Color(hex: "4B5D73"),
                secondary: Color(hex: "4E6152"),
                warning: Color(hex: "9E5747"),
                canvas: .platformCanvas,
                surface: .platformSurface
            )
        case .ocean:
            ThemePalette(
                accent: Color(hex: "2C6E8E"),
                secondary: Color(hex: "1F7A6C"),
                warning: Color(hex: "B5651D"),
                canvas: .dynamic(light: "EFF5F8", dark: "0B1620"),
                surface: .dynamic(light: "FFFFFF", dark: "132330")
            )
        case .sunset:
            ThemePalette(
                accent: Color(hex: "C1573B"),
                secondary: Color(hex: "C08A2E"),
                warning: Color(hex: "A83232"),
                canvas: .dynamic(light: "FBF1E7", dark: "1D1310"),
                surface: .dynamic(light: "FFFDFB", dark: "2A1B16")
            )
        case .forest:
            ThemePalette(
                accent: Color(hex: "2F5233"),
                secondary: Color(hex: "8A7B3E"),
                warning: Color(hex: "A0522D"),
                canvas: .dynamic(light: "EEF3EA", dark: "0E1710"),
                surface: .dynamic(light: "F7FAF5", dark: "17241A")
            )
        case .rose:
            ThemePalette(
                accent: Color(hex: "8C5470"),
                secondary: Color(hex: "B8798F"),
                warning: Color(hex: "9C3B4A"),
                canvas: .dynamic(light: "FBF0F2", dark: "1C1218"),
                surface: .dynamic(light: "FFF8FA", dark: "28191F")
            )
        case .midnight:
            ThemePalette(
                accent: Color(hex: "6C63FF"),
                secondary: Color(hex: "3FA796"),
                warning: Color(hex: "D98E04"),
                canvas: .dynamic(light: "EEF0F6", dark: "0A0A12"),
                surface: .dynamic(light: "F7F7FC", dark: "15151F")
            )
        case .mono:
            ThemePalette(
                accent: Color(hex: "3A3A3C"),
                secondary: Color(hex: "6E6E73"),
                warning: Color(hex: "8A4B3D"),
                canvas: .dynamic(light: "F5F5F5", dark: "111111"),
                surface: .dynamic(light: "FFFFFF", dark: "1C1C1E")
            )
        }
    }

    /// Small preview dots for the theme picker.
    var swatchColors: [Color] {
        let p = palette
        return [p.accent, p.secondary, p.warning]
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
