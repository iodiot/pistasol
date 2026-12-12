import MapLibre
import PistaSolKit

/// How a court looks, on the map and in its card: coloured by its sun, with the shade on it. The one picked looks the same; waves run
/// out from it.
enum CourtLook {
    /// A piece of shade on a court.
    struct Shade: Sendable {
        var ring: [GeoPoint]
        var holes: [[GeoPoint]]
        var exposure: String
    }

    /// The colour of the sun or the shade; with the sun down, `noSun`.
    static func colour(_ exposure: Exposure, noSun: UIColor) -> UIColor {
        switch exposure {
        case .sun, .partly: StyleE.courtSun
        case .shade: StyleE.courtShade
        case .underRoof: StyleE.courtRoof
        case .noSun, .unknown: noSun
        }
    }

    /// The colour with the sun down: at sunset still that of shade, turning to the night's through dusk.
    static func noSun(altitudeDeg: Double) -> UIColor {
        StyleE.courtShade.mixed(with: StyleE.courtNoSun, amount: duskProgress(altitudeDeg: altitudeDeg))
    }

    /// The shade on a court of this colour.
    static func shade(_ exposure: Exposure) -> UIColor { StyleE.shaded(colour(exposure, noSun: StyleE.courtNoSun)) }

    // MARK: - For the map's layers

    static func fill(noSun: UIColor) -> NSExpression {
        match([.sun, .partly, .shade, .underRoof], other: noSun) { colour($0, noSun: noSun) }
    }

    static var shade: NSExpression { match([.sun, .partly, .shade], other: shade(.noSun)) { shade($0) } }

    private static func match(_ exposures: [Exposure], other: UIColor, _ colour: (Exposure) -> UIColor) -> NSExpression {
        NSExpression(forMLNMatchingKey: NSExpression(forKeyPath: "exposure"),
                     in: Dictionary(uniqueKeysWithValues: exposures.map { (NSExpression(forConstantValue: $0.rawValue), NSExpression(forConstantValue: colour($0))) }),
                     default: NSExpression(forConstantValue: other))
    }
}
