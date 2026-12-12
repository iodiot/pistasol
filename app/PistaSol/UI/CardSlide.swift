import SwiftUI
import UIKit

/// Slides a card up and down. The card itself lies where it will rest from the start, and only its picture moves, by
/// Core Animation: the system draws that at the display's full rate even while the app is busy, and nothing in the card
/// is laid out again on the way. (Moved by SwiftUI it ran at 60 frames a second on a 120 Hz screen, and the calendar
/// squeezed its rows while it crossed the screen's bottom edge.)
@MainActor
final class CardSlide {
    private static let key = "slide"
    private static let path = "transform.translation.y"

    fileprivate weak var layer: CALayer?
    private var run = 0

    /// Where the picture is now, in points below its place.
    private var now: CGFloat {
        guard let layer, layer.animation(forKey: Self.key) != nil else { return 0 }
        return (layer.presentation()?.value(forKeyPath: Self.path) as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
    }

    /// Holds the picture `down` points below its place.
    func hold(_ down: CGFloat) {
        run += 1
        let still = CABasicAnimation(keyPath: Self.path)
        still.fromValue = down
        still.toValue = down
        still.duration = .greatestFiniteMagnitude
        still.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        layer?.add(still, forKey: Self.key)
    }

    /// Springs from `start`, or else from where the picture is, to `down` points below its place, then does `after`, unless moved again.
    func spring(from start: CGFloat? = nil, to down: CGFloat, duration: TimeInterval, bounce: CGFloat, after: (() -> Void)? = nil) {
        guard let layer else { after?(); return }
        let from = start ?? now
        run += 1
        let mine = run
        let spring = CASpringAnimation(perceptualDuration: duration, bounce: bounce)
        spring.keyPath = Self.path
        spring.fromValue = from
        spring.toValue = down
        spring.duration = spring.settlingDuration
        spring.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        if down != 0 {   // gone: it stays away until it is taken off the screen
            spring.fillMode = .forwards
            spring.isRemovedOnCompletion = false
        }
        layer.add(spring, forKey: Self.key)
        guard let after else { return }
        // a spring creeps to its end long after it looks there
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration + 0.05))
            if self?.run == mine { after() }
        }
    }
}

/// A screenful of SwiftUI in a view of its own, for `slide` to move.
struct CardHost<Content: View>: UIViewControllerRepresentable {
    let slide: CardSlide
    /// The card is laid out and drawn, out of sight: it can come in.
    let ready: () -> Void
    @ViewBuilder let content: Content

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller(rootView: Rooted(content: content, environment: context.environment))
        controller.view.backgroundColor = .clear
        controller.ready = ready
        slide.layer = controller.view.layer
        slide.hold(4000)
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.rootView = Rooted(content: content, environment: context.environment)
    }

    /// What is in a hosting controller does not get the environment around it by itself.
    struct Rooted: View {
        let content: Content
        let environment: EnvironmentValues
        var body: some View { content.environment(\.self, environment) }
    }

    final class Controller: UIHostingController<Rooted> {
        var ready: (() -> Void)?
        private var link: CADisplayLink?
        private var frames = 0

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard ready != nil, link == nil else { return }
            link = CADisplayLink(target: self, selector: #selector(frame))
            link?.add(to: .main, forMode: .common)
        }

        /// The first frame draws the card, which takes longer than a frame; the slide starts on the one after it.
        @objc private func frame() {
            frames += 1
            guard frames == 2 else { return }
            link?.invalidate()
            ready?()
            ready = nil
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            link?.invalidate()
        }
    }
}
