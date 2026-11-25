import Foundation
import Observation
import PistaSolKit

struct PlaceLabel: Identifiable, Equatable {
    var id: String { name }
    var name: String
    var point: CGPoint
}

@Observable @MainActor
final class AppModel {
    let pack: CityPack
    let packDirectory: URL
    let courts: [Court]
    let clubs: [Club]
    var date: Date = .now
    var selectedCourtID: String?
    var placeLabels: [PlaceLabel] = []

    var timeZone: TimeZone { pack.timeZone }
    var center: GeoPoint { GeoPoint(lon: pack.manifest.center[0], lat: pack.manifest.center[1]) }

    init(pack: CityPack, directory: URL) throws {
        self.pack = pack
        packDirectory = directory
        courts = try pack.courts()
        clubs = try pack.clubs()
    }

    static func load() -> AppModel? {
        guard let dir = Bundle.main.url(forResource: "Pack", withExtension: nil),
              let pack = try? CityPack(directory: dir) else { return nil }
        return try? AppModel(pack: pack, directory: dir)
    }
}
