import SwiftUI
import UIKit

extension UIFont {
    /// SF Rounded at a given size/weight. The rounded design has to come from a descriptor —
    /// there is no direct `UIFont.roundedSystemFont` initialiser.
    static func rounded(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }
}

enum Typography {
    /// SwiftUI's `.fontDesign` does not reach navigation bar titles, which UIKit still draws.
    /// Setting the appearance here keeps "Good evening" in the same voice as everything under it.
    static func applyRoundedNavigationTitles() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.largeTitleTextAttributes = [.font: UIFont.rounded(size: 34, weight: .bold)]
        appearance.titleTextAttributes = [.font: UIFont.rounded(size: 17, weight: .semibold)]

        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().compactAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
    }

    /// Font helpers for new design system (uses system fonts until custom fonts are added to project)
    static func sourceSerif(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        // TODO: Replace with Source Serif 4 when added to Xcode project
        return .system(size: size, weight: weight, design: .default)
    }

    static func publicSans(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        // TODO: Replace with Public Sans when added to Xcode project
        return .system(size: size, weight: weight, design: .default)
    }

    static func jetbrainsMono(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        // TODO: Replace with JetBrains Mono when added to Xcode project
        return .system(size: size, weight: weight, design: .monospaced)
    }
}

enum Theme {
    /// Every color below is read fresh from the active `AppTheme` each time it's accessed, so
    /// switching themes in Settings updates every view that reads these during `body` without
    /// those views needing to know themes exist.
    private static var palette: ThemePalette { ThemeManager.shared.selected.palette }

    /// Booked/scheduled work color (named for the original theme's slate blue).
    static var slate: Color { palette.accent }
    /// Done/positive color (named for the original theme's moss green).
    static var moss: Color { palette.secondary }
    /// A muted, non-alarming "careful" color, tuned per theme to sit against its other tones.
    static var warning: Color { palette.warning }

    /// Primary accent — scheduled work, important UI.
    static var accent: Color { palette.accent }
    /// Text and icons on an `accent` fill — white in light mode, near-black in dark.
    static var onAccent: Color { palette.onAccent }

    /// Surfaces and backgrounds
    static var surface: Color { palette.surface }
    static var canvas: Color { palette.canvas }

    static let cardCorner: CGFloat = 16
    static let gutter: CGFloat = 20

    /// Raised surface for sheets, one step up from the black canvas so a sheet doesn't blend into
    /// the dimmed screen behind it. Spelled out rather than `.secondarySystemBackground`, which
    /// resolves to a lighter elevated variant (#2C2C2E) once it's inside a sheet.
    static let sheet = Color.dynamic(light: "F2F2F7", dark: "1C1C1E")
    /// Buttons sitting on `sheet`.
    static let sheetControl = Color.dynamic(light: "FFFFFF", dark: "3A3A3C")
}

extension Color {
    /// Reads a habit's stored `colorHex` (no leading `#`) — models store color as a plain hex
    /// string rather than a `Color`, so the Models layer never has to import SwiftUI.
    init(hex: String) {
        var value: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }

    /// The inverse of `init(hex:)`, for writing a `ColorPicker` selection back into `colorHex`.
    func toHex() -> String {
        let resolved = UIColor(self).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous))
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}

struct SectionHeading: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.caption)
            .fontWeight(.semibold)
            .kerning(0.8)
            .foregroundStyle(.secondary)
    }
}

enum Format {
    static func duration(minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        let hours = minutes / 60
        let remainder = minutes % 60
        return remainder == 0 ? "\(hours) hr" : "\(hours)h \(remainder)m"
    }

    static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func range(_ start: Date, _ end: Date) -> String {
        "\(clock(start)) – \(clock(end))"
    }

    static func relativeDay(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInTomorrow(date) { return "Tomorrow" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.wide).month().day())
    }

    static func timer(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    static func weekLabel(_ weekStart: Date) -> String {
        weekStart.formatted(.dateTime.month(.abbreviated).day())
    }
}
