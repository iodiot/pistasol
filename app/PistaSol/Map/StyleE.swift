import PistaSolKit
import SwiftUI
import UIKit

/// Style "E": warm Mediterranean palette, live shadows, serif type.
enum StyleE {
    static let land = UIColor(hex: 0xF3E4CB)
    static let building = UIColor(hex: 0xE7A47C)
    static let avenue = UIColor(hex: 0xFFF4DF)
    static let water = UIColor(hex: 0x8CC3CF)
    static let park = UIColor(hex: 0xB9C995)
    /// Tree crowns around the selected court, a deeper green than the parks, so a tree's shadow has a tree.
    static let crown = UIColor(hex: 0x93AB74)
    static let accent = UIColor(hex: 0xE8613C)
    /// Cool grey-mauve: land blended with 25 % ink, opaque so overlapping shadows never darken.
    /// (The earlier warm tan read as more terracotta, not as shade.)
    static let shadow = UIColor(hex: 0xC1B6AF)
    /// Map shadows are ink at this opacity: the same colour as `shadow` over land, and see-through elsewhere.
    static let shadowOpacity = 0.25
    static let courtSun = UIColor(hex: 0xFFC53D)
    static let courtShade = UIColor(hex: 0x5B7CFA)
    static let courtNoSun = UIColor(hex: 0xC9B9A6)
    static let courtRoof = UIColor(hex: 0xB8B0A8)
    static let sheet = UIColor(hex: 0xFFFAF0)
    static let sheetText = UIColor(hex: 0x4A2F20)
    static let secondaryText = UIColor(hex: 0x9A7A66)
    static let night = UIColor(hex: 0x1D2440)
    /// Deep indigo "ink" for the sun path and selection: stands out on terracotta, where the red accent got lost.
    static let ink = UIColor(hex: 0x2B2D5C)
    static let halo = UIColor(hex: 0xFFF8EC)
    /// Wind: a deep sea blue, distinct from the ink sun path and the court colours.
    static let wind = UIColor(hex: 0x1F7A99)
    /// Wind of 20–30 km/h: ochre, still readable over the blue court and the warm map.
    static let windModerate = UIColor(hex: 0xC98A12)
    /// Wind from 30 km/h: terracotta red.
    static let windStrong = UIColor(hex: 0xC8402F)

    /// The wind arrow's colour, from calm blue to red as the wind gets stronger.
    static func wind(kmh: Double) -> UIColor {
        switch windStrength(kmh: kmh) {
        case .light: wind
        case .moderate: windModerate
        case .strong: windStrong
        }
    }

    /// Shade drawn on a court: ink at 38 % over the court's own colour, precomputed so it can be drawn opaque.
    static func shaded(_ base: UIColor) -> UIColor { base.mixed(with: ink, amount: 0.38) }

    static func serif(_ size: CGFloat, italic: Bool = false, bold: Bool = false) -> Font {
        let name = bold ? (italic ? "Georgia-BoldItalic" : "Georgia-Bold") : (italic ? "Georgia-Italic" : "Georgia")
        return .custom(name, size: size)
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    func mixed(with other: UIColor, amount t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

extension Color {
    init(_ ui: UIColor) { self.init(uiColor: ui) }
}
