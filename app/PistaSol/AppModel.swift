import Foundation
import Observation
import PistaSolKit

/// A court's number drawn over the court on the map.
@Observable @MainActor
final class AppModel {
    let pack: CityPack
    let packDirectory: URL
    let courts: [Court]
    let clubs: [Club]
    let sceneCache: ShadowSceneCache
    let courtScenes: CourtSceneCache
    let weatherStore: WeatherStore
    private var shown: ShownTime
    /// The moment shown. Setting it is the person picking one; otherwise it runs with the clock.
    var date: Date {
        get { shown.date }
        set { shown.pick(newValue) }
    }
    var selectedCourtID: String?
    /// The card's frame on screen (a bottom card, or a side panel on wide screens); the map keeps the selected court clear of it.
    var panelFrame: CGRect = .zero
    /// Bottom edge of the top bar on screen (it wraps to two rows on narrow screens).
    var topBarBottom: CGFloat = 0
    /// The system places a vertical bar on this scene (iPhone Duo): the map tools live in it as toolbar items.
    var hasVerticalBar = false
    /// Which map tools show over the card's corner, by the room between the top bar and the card: settings, filters and
    /// locate; with less room locate alone, or none: closing the card brings them back.
    var tools: MapTools {
        guard panelFrame != .zero else { return .all }
        let room = panelFrame.minY - topBarBottom - 2 * mapControlMargin
        let all = 3 * mapControlSize + 2   // with the lines between them
        return room >= all ? .all : room >= mapControlSize ? .locate : .none
    }
    /// What the court's card shows; kept here so a language switch, which rebuilds the views, leaves it there.
    var cardTab = CardTab.court
    var isScrubbing = false
    let location = LocationController()
    /// Where the map should fly next (search result, "where am I"); the map clears it.
    var flyTo: GeoPoint?
    var flyZoom: Double = 16.5
    /// Updated by the map on every camera change.
    var mapCentre: GeoPoint = GeoPoint(lon: 2.17, lat: 41.39)
    /// The map's zoom, once it has moved.
    var mapZoom: Double?
    var toast: String?
    /// The person is correcting the selected court's mistakes.
    var fixing = false
    /// Corrections that could not be sent, and the names they were sent under: they are there when the page is opened again.
    @ObservationIgnored var unsentFix: (fix: ClubFix, tried: [String: (id: String, summary: String)])?
    /// Something is open over the map, or the time slider is held: no moment to change the data under it.
    var isBusy = false
    /// Busy with something another city coming up would take away (the list of cities is not: it is where one is asked for).
    var isOccupied = false
    /// Settings are open (from the map's tools, or the iPhone Duo's vertical bar).
    var showSettings = false
    var outdoorOnly = false
    var litOnly = false
    var publicOnly = false
    var filtersActive: Bool { outdoorOnly || litOnly || publicOnly }
    /// Kept between calls: the map asks for it on every frame it moves, and a city has up to some 1,600 courts.
    var visibleCourts: [Court] {
        let key = [outdoorOnly, litOnly, publicOnly]
        if let cached = visibleCache, cached.key == key { return cached.courts }
        let found = filterCourts(courts, outdoorOnly: outdoorOnly, litOnly: litOnly, publicOnly: publicOnly)
        visibleCache = (key, found)
        return found
    }
    @ObservationIgnored private var visibleCache: (key: [Bool], courts: [Court])?
    /// Sun state per court id for the current date, filled by the map after each refresh.
    var courtStates: [String: CourtSunState] = [:]
    /// Sun/shade through the day for the selected court, for the slider track and the sheet.
    var selectedProfile: [(Date, Exposure)]?
    /// The same round the horizon, for the ring round the court on the map and in the card.
    var selectedDay: [SunRingBand] = []
    /// Sunrise and sunset at the selected court on the shown day.
    var selectedTimes = SunTimes()
    /// The same for the day after: the best time moves to it when the shown day has no time to play left.
    var nextDayProfile: [(Date, Exposure)]?
    /// Shadows on the selected court in its own frame, for the sheet's diagram.
    var selectedDiagram: CourtDiagram?
    /// Debug/screenshot hook: initial camera from launch arguments (-PSCamera "lon,lat,zoom").
    var initialCamera: (lon: Double, lat: Double, zoom: Double)?

    var timeZone: TimeZone { pack.timeZone }
    var center: GeoPoint { GeoPoint(lon: pack.manifest.center[0], lat: pack.manifest.center[1]) }

    func isInsideCity(_ p: GeoPoint) -> Bool {
        let b = pack.manifest.bbox
        return p.lon >= b[0] && p.lon <= b[2] && p.lat >= b[1] && p.lat <= b[3]
    }
    var selectedCourt: Court? { courts.first { $0.id == selectedCourtID } }
    func club(for court: Court) -> Club? { clubs.first { $0.id == court.clubID } }
    @ObservationIgnored private var amenityCache: [String: [Amenity]] = [:]
    func amenities(for court: Court) -> [Amenity] {
        let key = court.clubID ?? ""
        if let hit = amenityCache[key] { return hit }
        let rows = (try? pack.amenities(clubID: key)) ?? []
        amenityCache[key] = rows
        return rows
    }

    /// Weather is cached per club (or per court when it has no club).
    func weatherPlace(for court: Court) -> String { court.clubID ?? court.id }
    /// The weather in the middle of the city, for the whole map.
    static let cityPlace = "city"

    /// The forecast the map and the card go by for the shown day: at the court picked, or else in the city.
    var forecast: ForecastDay? { forecast(on: date) }
    func forecast(on day: Date) -> ForecastDay? {
        for place in [selectedCourt.map(weatherPlace), Self.cityPlace] {
            if let place, case .loaded(let found?)? = weatherStore.state(place: place, day: day, timeZone: timeZone) { return found }
        }
        return nil
    }

    /// What is between the sun and the courts at the time shown.
    var sky: Sky { forecast?.hour(at: date)?.sky ?? .open }

    /// `launchArguments`: take the day, camera and court from the launch arguments (screenshots, tests); only the
    /// first city shown does.
    init(pack: CityPack, directory: URL, launchArguments: Bool = true) throws {
        self.pack = pack
        packDirectory = directory
        courts = try pack.courts()
        clubs = try pack.clubs()
        sceneCache = ShadowSceneCache(pack: pack)
        courtScenes = CourtSceneCache(pack: pack)
        let defaults = UserDefaults.standard
        let offline = defaults.bool(forKey: "PSNoNetwork")
        let provider: any WeatherProvider = offline ? FailingWeatherProvider()
            : defaults.string(forKey: "PSFakeWeather").map { FakeWeatherProvider(kind: $0) } ?? WeatherKitProvider()
        weatherStore = WeatherStore(provider: provider, fallback: offline ? nil : OpenMeteoProvider(),
                                    airClient: AirClient(offline: offline))
        shown = (launchArguments ? Self.launchDate(defaults.string(forKey: "PSDate"), timeZone: pack.timeZone) : nil)
            .map(ShownTime.init(fixed:)) ?? ShownTime(now: .now)
        let camera = launchArguments ? defaults.string(forKey: "PSCamera")?.split(separator: ",").compactMap { Double($0) } : nil
        initialCamera = camera?.count == 3 ? (camera![0], camera![1], camera![2]) : nil
        selectedCourtID = launchArguments ? defaults.string(forKey: "PSCourt") : nil
    }

    // MARK: - The time

    func showNow() { shown.showNow(.now) }

    /// The clock moved on.
    func tick() { if !isScrubbing { shown.tick(now: .now) } }

    func left() { shown.left(at: .now) }
    func cameBack() { shown.cameBack(at: .now) }

    /// Another city: the same day and hour.
    func takeTime(from old: AppModel) {
        shown = old.shown
        shown.move(from: old.timeZone, to: timeZone)
    }

    /// A newer pack of the same city: everything stays as the person has it.
    func takePlace(of old: AppModel) {
        takeTime(from: old)
        outdoorOnly = old.outdoorOnly
        litOnly = old.litOnly
        publicOnly = old.publicOnly
        if let id = old.selectedCourtID, courts.contains(where: { $0.id == id }) {
            selectedCourtID = id
            cardTab = old.cardTab
        }
        if let zoom = old.mapZoom { initialCamera = (old.mapCentre.lon, old.mapCentre.lat, zoom) }
    }

    /// Parses "2026-12-21T10:00" as local time in the city's time zone.
    static func launchDate(_ text: String?, timeZone: TimeZone) -> Date? {
        guard let text else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return f.date(from: text)
    }

    static func load(directory dir: URL, launchArguments: Bool) -> AppModel? {
        guard let pack = try? CityPack(directory: dir) else { return nil }
        return try? AppModel(pack: pack, directory: dir, launchArguments: launchArguments)
    }
}

enum MapTools { case all, locate, none }
