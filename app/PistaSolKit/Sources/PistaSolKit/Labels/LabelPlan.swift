import Foundation

/// Which names the map shows at which zoom. Worked out once for the whole city and not for what is on the screen:
/// then moving the map changes nothing, and zooming out only takes names away, one after another.
public enum LabelPlan {
    public struct Label: Sendable {
        public var at: GeoPoint
        /// The box of its text, in points.
        public var width: Double, height: Double
        public init(at: GeoPoint, width: Double, height: Double) { self.at = at; self.width = width; self.height = height }
    }

    /// The zoom from which each label has room, given the labels before it, which go first. From there on it always
    /// has: zoomed in, places only draw apart. `air` is the least gap between two texts, `turned` the map's direction.
    public static func minZooms(_ labels: [Label], air: Double, turned: Double = 0) -> [Double] {
        let at = labels.map { onScreen($0.at, zoom: 0, turned: turned) }
        var from: [Double] = []
        from.reserveCapacity(labels.count)
        for i in labels.indices {
            var zoom = -Double.infinity
            for j in 0..<i {
                let dx = abs(at[i].x - at[j].x), dy = abs(at[i].y - at[j].y)
                let wide = (labels[i].width + labels[j].width) / 2 + air, tall = (labels[i].height + labels[j].height) / 2 + air
                let clear = log2(min(wide / dx, tall / dy))   // a zero distance gives infinity: never clear that way
                // the other one is in the way only once it shows itself
                if clear > from[j] { zoom = max(zoom, clear) }
            }
            from.append(zoom)
        }
        return from
    }

    /// Where a place is on an endless screen, in points, with the map at `zoom` and turned to `turned` degrees.
    static func onScreen(_ p: GeoPoint, zoom: Double, turned: Double = 0) -> (x: Double, y: Double) {
        let size = 512 * pow(2, zoom)
        let x = (p.lon + 180) / 360 * size
        let y = (1 - asinh(tan(p.lat * .pi / 180)) / .pi) / 2 * size
        let turn = turned * .pi / 180
        return (x * cos(turn) + y * sin(turn), y * cos(turn) - x * sin(turn))
    }
}
