import MapLibre
import PistaSolKit

/// Turns PistaSolKit geometry into MapLibre features.
enum ShadowFeatures {
    static func coordinates(_ ring: [GeoPoint]) -> [CLLocationCoordinate2D] {
        ring.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
    }

    static func polygon(_ ring: [GeoPoint], holes: [[GeoPoint]] = [], attributes: [String: Any] = [:]) -> MLNPolygonFeature {
        func closed(_ ring: [GeoPoint]) -> [CLLocationCoordinate2D] {
            var coords = coordinates(ring)
            if let first = coords.first, let last = coords.last, first.latitude != last.latitude || first.longitude != last.longitude {
                coords.append(first)
            }
            return coords
        }
        let coords = closed(ring)
        let interiors = holes.map { hole -> MLNPolygon in
            let h = closed(hole)
            return MLNPolygon(coordinates: h, count: UInt(h.count))
        }
        let feature = MLNPolygonFeature(coordinates: coords, count: UInt(coords.count), interiorPolygons: interiors)
        feature.attributes = attributes
        return feature
    }

    static func line(_ points: [GeoPoint], attributes: [String: Any]) -> MLNPolylineFeature {
        let coords = coordinates(points)
        let feature = MLNPolylineFeature(coordinates: coords, count: UInt(coords.count))
        feature.attributes = attributes
        return feature
    }

    static func point(_ p: GeoPoint, attributes: [String: Any]) -> MLNPointFeature {
        let feature = MLNPointFeature()
        feature.coordinate = CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)
        feature.attributes = attributes
        return feature
    }

    /// The court's outline, or a nominal 20 x 10 m rectangle for courts mapped as a point.
    static func courtRing(_ court: Court) -> [GeoPoint] {
        // the court its shade is worked out for, so the map and the court diagram show the same court
        if let footprint = courtFootprint(court: court) { return footprint }
        if let polygon = court.polygon, polygon.count >= 4 { return polygon }
        let proj = LocalProjection(origin: court.center)
        let b = (court.bearingDeg ?? 0) * .pi / 180
        let u = LocalPoint(x: sin(b), y: cos(b)), v = LocalPoint(x: cos(b), y: -sin(b))
        let corners = [u * -10 + v * -5, u * 10 + v * -5, u * 10 + v * 5, u * -10 + v * 5]
        return corners.map(proj.unproject)
    }
}
