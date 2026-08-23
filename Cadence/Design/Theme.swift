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

    /// Accent is now slate (primary accent, scheduled work, important UI)
    static let accent = slate

    /// Surfaces and backgrounds
    static let surface = Color(.secondarySystemGroupedBackground)
    static let canvas = Color(.systemGroupedBackground)

    static let cardCorner: CGFloat = 16
    static let gutter: CGFloat = 20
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
