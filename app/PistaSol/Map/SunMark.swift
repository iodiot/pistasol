import PistaSolKit
import UIKit

/// The sun, the moon and what hides the sun as they are drawn on the ring round a court, on the map and in its card.
enum SunMark {
    static let rayColour = StyleE.courtSun.mixed(with: StyleE.accent, amount: 0.55)
    /// The part of the ring with no sun.
    static let trackColour = StyleE.courtNoSun.mixed(with: StyleE.sheet, amount: 0.45)
    /// How far the rays reach from the middle of a sun of this radius.
    static func reach(_ radius: CGFloat) -> CGFloat { radius * 1.6 }

    static func disc(_ radius: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2), transform: nil) }

    static func rays(_ radius: CGFloat) -> CGPath {
        let rays = CGMutablePath()
        for i in 0..<12 {
            let a = CGFloat(i) * .pi / 6
            for (j, r) in [radius * 1.3, reach(radius)].enumerated() {
                let p = CGPoint(x: cos(a) * r, y: sin(a) * r)
                if j == 0 { rays.move(to: p) } else { rays.addLine(to: p) }
            }
        }
        return rays
    }

    static func crescent(_ radius: CGFloat) -> CGPath {
        let s = radius / 12
        return CGPath(ellipseIn: CGRect(x: -7.5 * s, y: -7 * s, width: 14 * s, height: 14 * s), transform: nil)
            .subtracting(CGPath(ellipseIn: CGRect(x: -3 * s, y: -8.5 * s, width: 12 * s, height: 12 * s), transform: nil))
    }

    /// The disc of a cloud, which stands where the sun is behind it.
    static let cloudColour = UIColor(hex: 0x75839F)

    static func symbol(_ sky: Sky) -> String {
        switch sky {
        case .open: "sun.max.fill"
        case .cloud: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .storm: "cloud.bolt.rain.fill"
        }
    }

    static func colour(_ light: CourtLight) -> UIColor {
        switch light {
        case .sun: StyleE.courtSun
        case .shade: StyleE.courtShade
        case .roof: StyleE.courtRoof
        }
    }
}
