import Foundation

struct Quote: Identifiable, Hashable {
    let id: Int
    let text: String
    let author: String
}

/// Bundled locally, not fetched — it costs nothing, works on a plane, and never turns a
/// calm screen into a loading spinner. Short, widely-circulated aphorisms, all attributed.
enum QuoteLibrary {
    static let all: [Quote] = [
        .init(id: 0, text: "You have power over your mind — not outside events. Realise this, and you will find strength.", author: "Marcus Aurelius"),
        .init(id: 1, text: "We suffer more often in imagination than in reality.", author: "Seneca"),
        .init(id: 2, text: "It is not that we have a short time to live, but that we waste a lot of it.", author: "Seneca"),
        .init(id: 3, text: "No man is free who is not master of himself.", author: "Epictetus"),
        .init(id: 4, text: "Well begun is half done.", author: "Aristotle"),
        .init(id: 5, text: "The impediment to action advances action. What stands in the way becomes the way.", author: "Marcus Aurelius"),
        .init(id: 6, text: "First say to yourself what you would be; then do what you have to do.", author: "Epictetus"),
        .init(id: 7, text: "How long are you going to wait before you demand the best for yourself?", author: "Epictetus"),
        .init(id: 8, text: "Begin at once to live, and count each separate day as a separate life.", author: "Seneca"),
        .init(id: 9, text: "Confine yourself to the present.", author: "Marcus Aurelius"),
        .init(id: 10, text: "The best revenge is not to be like your enemy.", author: "Marcus Aurelius"),
        .init(id: 11, text: "Luck is what happens when preparation meets opportunity.", author: "Seneca"),
        .init(id: 12, text: "He who is brave is free.", author: "Seneca"),
        .init(id: 13, text: "Waste no more time arguing what a good man should be. Be one.", author: "Marcus Aurelius"),
        .init(id: 14, text: "It is quality rather than quantity that matters.", author: "Seneca"),
        .init(id: 15, text: "Difficulties strengthen the mind, as labour does the body.", author: "Seneca"),
        .init(id: 16, text: "Nothing is enough for the man to whom enough is too little.", author: "Epicurus"),
        .init(id: 17, text: "We are what we repeatedly do. Excellence, then, is not an act but a habit.", author: "Will Durant"),
        .init(id: 18, text: "The obstacle is the path.", author: "Zen proverb"),
        .init(id: 19, text: "Whatever is well done, however humble, is noble.", author: "Marcus Aurelius"),
        .init(id: 20, text: "Do every act of your life as though it were the last act of your life.", author: "Marcus Aurelius"),
        .init(id: 21, text: "Man conquers the world by conquering himself.", author: "Zeno of Citium"),
        .init(id: 22, text: "The greater the difficulty, the more glory in surmounting it.", author: "Epicurus"),
        .init(id: 23, text: "Hold on to what is right, no matter the pressure.", author: "Epictetus"),
        .init(id: 24, text: "Every new beginning comes from some other beginning's end.", author: "Seneca"),
        .init(id: 25, text: "You become what you give your attention to.", author: "Epictetus"),
        .init(id: 26, text: "The mind that is anxious about the future is miserable.", author: "Seneca"),
        .init(id: 27, text: "Not to feel exasperated or defeated by the day is a kind of victory.", author: "Marcus Aurelius"),
        .init(id: 28, text: "Attach yourself to what is spiritually superior, regardless of what other people think.", author: "Epictetus"),
        .init(id: 29, text: "A gem cannot be polished without friction, nor a person perfected without trials.", author: "Seneca"),
        .init(id: 30, text: "Wherever there is a human being, there is an opportunity for kindness.", author: "Seneca"),
        .init(id: 31, text: "Very little is needed to make a happy life; it is all within yourself.", author: "Marcus Aurelius"),
        .init(id: 32, text: "If it is not right, do not do it. If it is not true, do not say it.", author: "Marcus Aurelius"),
        .init(id: 33, text: "The willing are led by fate, the reluctant dragged.", author: "Cleanthes"),
        .init(id: 34, text: "Associate with people who are likely to improve you.", author: "Seneca"),
        .init(id: 35, text: "No great thing is created suddenly.", author: "Epictetus"),
    ]

    /// Stable for a given day, so the quote does not shuffle every time the screen is opened.
    static func daily(for date: Date = Date(), calendar: Calendar = .current) -> Quote {
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        return all[abs(day) % all.count]
    }
}
