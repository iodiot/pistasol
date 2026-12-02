# Pista Sol: Weather, Amenities and the Full Court Card — Implementation Plan (plan 3 of 3)

**Goal:** The court card shows hourly weather, play warnings and the best time to play; the expanded card adds an hourly strip, air quality and pollen, club amenities and opening hours; the map gets filters, search by name and "where am I" with nearby courts; the UI ships in English, Spanish, Catalan and Ukrainian.

**Architecture:** The pipeline adds a `club_amenities` table (OSM POIs within 150 m of each club, plus on-site facilities from overrides). In the app, `PistaSolKit` gains pure models and logic — `HourlyWeather`, `AirQuality`, play warnings, best-time window, Open-Meteo decoding — tested with `swift test`; the app target fetches weather through a `WeatherProvider` backed by Apple WeatherKit and air quality from Open-Meteo, caching per club per hour.

**Tech Stack:** Swift 6, SwiftUI, WeatherKit, URLSession, Swift Testing, String Catalogs; Python pipeline (plan 1).

**Spec:** `docs/specs/padel-sun-map-design.md` — sections "Pricing", "Weather and amenities in the court card", "Data".

## Global Constraints

- Free app; Open-Meteo free tier for air quality and pollen (`https://air-quality-api.open-meteo.com/v1/air-quality`, hourly `european_aqi`, `grass_pollen`, `olive_pollen`, `birch_pollen`, `timezone=Europe/Madrid`).
- Weather: WeatherKit hourly forecast (temperature, apparent temperature, wind speed, wind gust, wind direction, precipitation chance, precipitation amount, UV index, condition symbol) and recent hours of precipitation. Beyond the forecast horizon show sun only. Apple Weather attribution (combined mark + legal page link from `WeatherService.shared.attribution`) wherever weather appears.
- Warning thresholds (exact): gusts ≥ 30 km/h, rain chance ≥ 40 %, any precipitation ≥ 0.2 mm in the 3 h before the chosen time, UV index ≥ 8, temperature ≥ 32 °C. Indoor/covered courts get no wind/rain/UV warnings.
- Best time today: longest run of ≥ 2 consecutive 15-minute steps (min 30 min) between now (or 08:00 for future days) and 22:00 where the court is `.shade` or `.partly`, rain chance < 40 %, gusts < 30 km/h and, when known, the club is open; ties → earliest. Shown as "Best time today: 20:00–21:30 — shade, 21°, light wind" (wind words: < 12 light, < 25 moderate, else strong).
- Amenity radius 150 m from the club centroid; kinds: `car_parking`, `bike_parking`, `bicing`, `metro`, `bus`, `tram`, `rail`, `cafe`, `restaurant`, `bar`, `drinking_water`, `toilets`, `fitness`, `ev_charging`, `sports_shop`. On-site override flags: `showers`, `lockers`, `changing_rooms`, `racket_rental`, `cafe_on_site`.
- Caching: weather and air per club per local hour, in memory; no network while scrubbing — one fetch per club per day range.
- Languages: English (base), Spanish, Catalan, Ukrainian via a String Catalog; all user-visible strings localised; numbers/times via `FormatStyle` with the device locale and the city's time zone.
- Colours: ink `#2B2D5C` for map overlays and UI accents on the map; red accent `#E8613C` only on the cream card; warning chip background `#FFE7A3`, text `#4A2F20`.
- iOS 27.0, iPhone; test on iPhone simulators. No AI-authorship mentions in commits; do not push.

## Review Focus

1. No network / WeatherKit unavailable / not entitled — card still shows sun data, weather row says "Weather unavailable", no spinner forever.
2. A day beyond the forecast horizon or in the past — no weather row, no warnings, best time uses sun only.
3. Indoor or covered court — no wind/rain/UV warnings, best time ignores sun/shade (any open hour qualifies).
4. Club with no amenities within 150 m and no overrides — the amenities section is hidden, not empty.
5. Location permission denied or the user is outside Barcelona — the locate button explains it once and the map stays on the city; search and nearby list still work (nearby sorted from the map centre).
6. Ukrainian or Catalan device language — no truncated buttons in the compact card on a 393-pt-wide iPhone.

---

### Task 1: Amenities in the pipeline

**Files:** Create `pipeline/padelpack/amenities.py`, `pipeline/tests/test_amenities.py`; modify `pipeline/padelpack/osm.py` (collect amenity POIs), `pipeline/padelpack/overrides.py` (`CLUB_FIELDS` += on-site flags), `pipeline/padelpack/pack.py` (table), `pipeline/tests/make_fixture.py` (a café 60 m and a parking 400 m from `way/200`).

**Interfaces:**
- Produces: `RawFeatures.amenities: list[RawFeature]`; `build_amenities(clubs, raw) -> list[Amenity]`, `Amenity(club_id: str, kind: str, count: int, nearest_m: float, source: Literal["osm", "override"])`; pack table `club_amenities(club_id TEXT, kind TEXT, count INT, nearest_m REAL, source TEXT, PRIMARY KEY(club_id, kind))`.
- OSM mapping: `amenity=parking`→car_parking, `amenity=bicycle_parking`→bike_parking, `amenity=bicycle_rental` with `network~Bicing`→bicing, stops via `transit._stop_kind` (metro/bus/tram/rail), `amenity=cafe|restaurant|bar|drinking_water|toilets|charging_station(→ev_charging)`, `leisure=fitness_centre`→fitness, `shop=sports`→sports_shop.
- Overrides: club fields `showers`, `lockers`, `changing_rooms`, `racket_rental`, `cafe_on_site` (bool) → rows with `count=1, nearest_m=0, source="override"`.

- [ ] Failing tests: fixture club `way/200` gets `cafe` count 1 with nearest ≈ 60 m (±5) and no `car_parking`; a club override `{"showers": true}` yields a `showers` row with source `override`; a club with nothing nearby gets no rows (Review Focus 4). → implement → `uv run pytest -q` passes → rebuild Barcelona (`uv run padelpack build barcelona --osm ../data/barcelona/city.osm.pbf`), regenerate the app fixture (`tests/make_app_fixture.sh`) → commit `Pipeline: club amenities within 150 m`.

### Task 2: Weather and air models in PistaSolKit

**Files:** Create `app/PistaSolKit/Sources/PistaSolKit/Weather/WeatherModels.swift`, `Weather/OpenMeteo.swift`, `Pack/Amenities.swift`; tests `WeatherTests.swift`, fixture `Fixtures/open-meteo-air.json` (the real response shape: `hourly.time`, `european_aqi`, `grass_pollen`, `olive_pollen`, `birch_pollen`).

**Interfaces:**
- `struct HourlyWeather: Sendable, Equatable { date: Date; temperatureC: Double; feelsLikeC: Double; windKmh: Double; gustKmh: Double; windFromDeg: Double; rainChance: Double /*0…1*/; rainMm: Double; uvIndex: Int; symbol: String }`
- `struct ForecastDay: Sendable { hours: [HourlyWeather]; func hour(at: Date) -> HourlyWeather?; func rainInLast(hours: Double, before: Date) -> Double }`
- `struct AirQuality: Sendable { date: Date; europeanAQI: Int?; grassPollen: Double?; olivePollen: Double?; birchPollen: Double? }`, `func decodeOpenMeteoAir(_ data: Data, timeZone: TimeZone) throws -> [AirQuality]`, `func openMeteoAirURL(lat: Double, lon: Double, day: Date, timeZone: TimeZone) -> URL`
- `protocol WeatherProvider: Sendable { func day(for location: GeoPoint, day: Date, timeZone: TimeZone) async throws -> ForecastDay? }` (nil beyond the horizon)
- `struct Amenity: Sendable { kind: String; count: Int; nearestM: Double; source: String }`, `CityPack.amenities(clubID:) throws -> [Amenity]` (empty when the table is missing, so old packs still load).

- [ ] Failing tests: decoding the fixture gives 24 rows with the first `europeanAQI == 52`; `openMeteoAirURL` contains `timezone=Europe%2FMadrid` and the four hourly fields; `ForecastDay.hour(at:)` returns the hour containing the time; `rainInLast(hours: 3, before:)` sums correctly; `amenities(clubID: "way/200")` on the fixture pack returns `cafe`. → implement → `swift test` → commit `PistaSolKit: weather, air and amenity models`.

### Task 3: Play warnings and best time

**Files:** Create `Sources/PistaSolKit/Weather/PlayAdvice.swift`; test `PlayAdviceTests.swift`.

**Interfaces:**
- `enum PlayWarning: Sendable, Equatable { case windy(gustKmh: Int), rainLikely(percent: Int), wetCourt(hoursAgo: Int), highUV(Int), heat(Int) }`
- `enum CourtWind: Sendable, Equatable { case calm, along(from: CourtEnd, kmh: Int), across(kmh: Int), diagonal(from: CourtEnd, kmh: Int) }` and `func courtWind(court: Court, weather: HourlyWeather) -> CourtWind?` — wind relative to the court axis: within ±30° of the axis = along (lobs from the upwind end drift long, from the downwind end fall short), within ±30° of the perpendicular = across, else diagonal; calm below 8 km/h; nil without a reliable orientation or for indoor/covered courts. The card shows it in words ("Wind along the court from A: lobs from A drift long") and as an arrow on the court diagram.
- `func playWarnings(court: Court, weather: ForecastDay, at: Date) -> [PlayWarning]` (thresholds from Global Constraints; none for `court.isUnderRoof`)
- `struct BestTime: Sendable, Equatable { start: Date; end: Date; exposure: Exposure; temperatureC: Double?; windWord: String? }`
- `func bestTime(court: Court, profile: [(Date, Exposure)], weather: ForecastDay?, openingHours: String?, from: Date, timeZone: TimeZone) -> BestTime?`; `opening_hours` parsing limited to the common `Mo-Su HH:MM-HH:MM` / `Mo-Fr …; Sa-Su …` forms, otherwise treated as unknown (always open).

- [ ] Failing tests: court bearing 0, wind from 180° at 20 km/h → `.along(from: .a, kmh: 20)`; from 90° → `.across(20)`; from 135° → `.diagonal(from: .a, …)`; 5 km/h → `.calm`; covered court → nil. Gusts 35 → `.windy(35)`; rain chance 0.5 → `.rainLikely(50)`; 1.2 mm two hours earlier → `.wetCourt(2)`; covered court with gusts 50 → `[]` (Review Focus 3); profile shade 20:00–21:30 with calm dry weather → that window; shade 20:00–21:45 with rain chance 0.6 at 20:00–21:00 → 21:00–21:45; a 15-minute window alone → nil; `weather == nil` → window from sun only (Review Focus 2); opening hours `Mo-Su 09:00-21:00` clips the end to 21:00. → implement → `swift test` → commit `PistaSolKit: play warnings and best time`.

### Task 4: WeatherKit and Open-Meteo in the app

**Files:** Create `app/PistaSol/Weather/WeatherKitProvider.swift`, `app/PistaSol/Weather/AirClient.swift`, `app/PistaSol/Weather/WeatherStore.swift`; modify `app/project.yml` (entitlement `com.apple.developer.weatherkit`), `AppModel.swift`.

**Interfaces:**
- `struct WeatherKitProvider: WeatherProvider` (maps `WeatherService.shared.weather(for:including: .hourly(startDate:endDate:))` to `ForecastDay`, km/h, 0…1 chance; returns nil beyond the returned range).
- `@Observable @MainActor final class WeatherStore { func dayWeather(for club: String, at: GeoPoint, day: Date) async -> Result<ForecastDay?, Error>; func air(...) async -> [AirQuality]; var attribution: WeatherAttribution? }` — in-memory cache keyed by club id + local day; failures cached for 10 min (Review Focus 1).
- [ ] **Manual step:** WeatherKit must be enabled for the App ID `io.github.iodiot.pistasol` (Xcode → Signing & Capabilities → + WeatherKit with automatic signing, or the developer portal). Ask the user to confirm it is enabled before verifying on the simulator.
- [ ] Verify on the iPhone 18 Pro simulator: selecting a court logs one WeatherKit request and one Open-Meteo request; scrubbing logs none; airplane-style failure (disable network via a launch argument `-PSNoNetwork 1` that makes the providers throw) shows "Weather unavailable". Commit `App: WeatherKit and Open-Meteo with per-club cache`.

### Task 5: Compact card weather row and warnings

**Files:** Create `app/PistaSol/UI/WeatherRow.swift`, `app/PistaSol/UI/WarningChips.swift`; modify `CourtSheet.swift`.

- [ ] Weather row under the time: SF Symbol from `symbol`, "24° · feels 26°", wind "14 km/h" with an arrow rotated by `windFromDeg + 180`, "gusts 28", rain "10%"; hidden for days without weather; "Weather unavailable" on failure. Warning chips below (only when `playWarnings` is non-empty). Apple Weather mark + "Legal" link in small type at the card bottom when weather is shown.
- [ ] Verify with screenshots on iPhone 18 Pro: a summer evening court with sun in eyes, a windy day (use `-PSFakeWeather windy` launch argument that swaps in a fixed `ForecastDay` for screenshots), an indoor court. Commit `App: weather row and play warnings in the court card`.

### Task 6: Expanded court card

**Files:** Create `app/PistaSol/UI/CourtDetail.swift`, `app/PistaSol/UI/HourlyStrip.swift`, `app/PistaSol/UI/AmenitiesSection.swift`; modify `PistaSolApp.swift` (`BottomPanel` gets a drag handle with two heights: compact and ~85 % of the screen; the map stays interactive above it).

- [ ] Hourly strip for the selected day (one column per hour from the slider range): court exposure bar (sun gold, partly gold with blue stroke, shade blue, night grey), weather symbol + temperature, wind arrow + speed, rain %; tapping a column sets the time. Best-time hint above it. Then air quality ("Air: good (EAQI 32)", pollen words: low/moderate/high by grains/m³ < 10 / < 50 / ≥ 50), amenities grouped (Getting there: metro, bus, Bicing, parking with nearest distance; Around: cafés, restaurants, bars, water, toilets; At the club: showers, lockers, changing rooms, racket rental, café — only verified on-site items), opening hours, buttons. Sections with no data are hidden (Review Focus 4).
- [ ] Verify by dragging the card up and down on the simulator; screenshots. Commit `App: expanded court card with hourly strip and amenities`.

### Task 7: Search and "where am I"

**Files:** Create `app/PistaSolKit/Sources/PistaSolKit/Pack/Search.swift` (+ `SearchTests.swift`), `app/PistaSol/UI/SearchSheet.swift`, `app/PistaSol/Map/LocationController.swift`; modify `TopBar.swift`, `MapView.swift`, `AppModel.swift`, `project.yml` (`INFOPLIST_KEY_NSLocationWhenInUseUsageDescription`: "Pista Sol shows the courts around you.").

**Interfaces:**
- `func searchClubsAndCourts(_ query: String, clubs: [Club], courts: [Court]) -> [SearchHit]` — case- and accent-insensitive (`"cafe"` finds `"Café"`, `"artos"` finds `"Artós"`), matches club names and addresses, prefix matches first, then contains; `struct SearchHit { clubID: String?; courtID: String; title: String; subtitle: String; center: GeoPoint }` (unnamed clubs appear as "Padel court · <address or district>").
- `func nearbyCourts(from: GeoPoint, courts: [Court], limit: Int = 20) -> [(Court, distanceM: Double)]` (haversine; one row per club, nearest court of the club).
- `LocationController` wraps `CLLocationManager` with when-in-use authorisation; the map shows the user location dot (`MLNMapView.showsUserLocation`) and a round ink "location" button above the bottom card recentres on the user (zoom 15). Outside the city bbox → toast "You're outside Barcelona" and stay on the city (Review Focus 5).
- [ ] Failing tests (`swift test`): accent-insensitive search finds `Artós` by `artos`; prefix before contains; empty query → no hits; `nearbyCourts` sorts by distance and returns one row per club. → implement → pass.
- [ ] UI: magnifier button in the top bar opens a search sheet with a field, live results, and below the field a "Near you" (or "Near the map centre" without permission) list with distances; tapping a result flies the map to the court (zoom 16.5) and selects it.
- [ ] Verify on iPhone 18 Pro with `xcrun simctl location <udid> set 41.3874,2.1686` (inside) and `48.8566,2.3522` (outside); screenshots. Commit `App: search by name and courts around me`.

### Task 8: Filters and localisation

**Files:** Create `app/PistaSol/UI/Filters.swift`, `app/PistaSol/Resources/Localizable.xcstrings`; modify `TopBar.swift`, `MapCoordinator.swift` (court features filtered), `AppModel.swift`.

- [ ] Filters menu (top bar, ink "line.3.horizontal.decrease" button): Outdoor only, Lit only, Public only; filtered-out courts are hidden on the map; the court count in the pill reflects the filter. PistaSolKit test: `filterCourts(_:outdoorOnly:litOnly:publicOnly:)` keeps unknown values for "outdoor only" (unknown roof is not excluded) but drops `lit == false`/`nil` for "lit only".
- [ ] String Catalog with every user-visible string, translated to es, ca, uk (translations written in this task and listed in the commit for the user to review); run the app in each language (`-AppleLanguages "(uk)"` etc.) on iPhone 18 Pro and screenshot the compact card (Review Focus 5). Commit `App: filters and en/es/ca/uk localisation`.
