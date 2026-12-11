import Foundation
import PistaSolKit

/// The rating prompt's memory, kept between launches.
enum Rating {
    static let storePage = URL(string: "https://apps.apple.com/app/id6845448587?action=write-review")!
    private static let key = "PSRating"

    private static var prompt: RatingPrompt {
        get {
            let saved = UserDefaults.standard.string(forKey: key).map { Data($0.utf8) }
            return saved.flatMap { try? JSONDecoder().decode(RatingPrompt.self, from: $0) } ?? RatingPrompt()
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            UserDefaults.standard.set(String(decoding: data, as: UTF8.self), forKey: key)
        }
    }

    static func used() { prompt.used(on: .now) }
    static var isDue: Bool { prompt.isDue(at: .now) }
    static func asked() { prompt.asked(at: .now) }
    static func openedStore() { prompt.openedStore(at: .now) }
}
