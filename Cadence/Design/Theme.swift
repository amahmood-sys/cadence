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
    /// New design color palette
    static let slate = Color(red: 0.294, green: 0.369, blue: 0.451) // #4B5D73
    static let moss = Color(red: 0.306, green: 0.382, blue: 0.322) // #4E6152
    static let paper = Color(red: 0.965, green: 0.953, blue: 0.925) // #F6F3EC
    /// A muted rust — for the rare moment something needs to read as "careful," without the
    /// alarm of system red against this palette's soft, earthy tones (slate/moss/paper).
    static let warning = Color(red: 0.62, green: 0.34, blue: 0.28) // muted terracotta

    /// Accent is now slate (primary accent, scheduled work, important UI)
    static let accent = slate

    /// Surfaces and backgrounds
    static let surface = Color(.secondarySystemGroupedBackground)
    static let canvas = Color(.systemGroupedBackground)

    static let cardCorner: CGFloat = 16
    static let gutter: CGFloat = 20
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
