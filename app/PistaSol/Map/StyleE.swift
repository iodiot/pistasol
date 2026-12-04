import SwiftUI
import UIKit

/// Style "E": warm Mediterranean palette, live shadows, serif type.
enum StyleE {
    static let land = UIColor(hex: 0xF3E4CB)
    static let building = UIColor(hex: 0xE7A47C)
    static let avenue = UIColor(hex: 0xFFF4DF)
    static let water = UIColor(hex: 0x8CC3CF)
    static let park = UIColor(hex: 0xB9C995)
    static let accent = UIColor(hex: 0xE8613C)
    /// Cool grey-mauve: land blended with 25 % ink, opaque so overlapping shadows never darken.
    /// (The earlier warm tan read as more terracotta, not as shade.)
    static let shadow = UIColor(hex: 0xC1B6AF)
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

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

extension Color {
    init(_ ui: UIColor) { self.init(uiColor: ui) }
}
