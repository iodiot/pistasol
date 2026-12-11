import UIKit

/// What the hand feels. UIKit's generators, which are readied as the finger comes down and can be as firm as needed;
/// SwiftUI's `sensoryFeedback` was not felt on the phone.
@MainActor
enum Haptics {
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)

    /// A finger took hold of something that will answer.
    static func prepare() {
        medium.prepare()
        heavy.prepare()
    }

    /// A step of the time slider; `firm` where the sun comes or goes.
    static func tick(firm: Bool) {
        if firm { heavy.impactOccurred() } else { medium.impactOccurred(intensity: 0.8) }
        prepare()
    }

    /// A card pulled by its handle snaps to another height or away.
    static func snap() { medium.impactOccurred() }
}
