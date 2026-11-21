# Pista Sol App: Map, Sun and Shadows — Implementation Plan (plan 2 of 3)

**Goal:** An iPhone app that opens on a style-E map of Barcelona from the bundled city pack, shows every padel court coloured by sun/shade at the chosen moment, casts live building and tree shadows as you scrub time, and opens a court sheet with the shadow on the court and "sun in eyes" for each end.

**Architecture:** Pure logic lives in a local Swift package `PistaSolKit` (pack reading via SQLite3, sun position, shadow geometry, court exposure), tested with `swift test` on the Mac. The app target (SwiftUI, iOS 27.1) wraps `MLNMapView` (MapLibre Native 7.1) in a `UIViewRepresentable`, renders the basemap from the bundled `basemap.pmtiles` with a hand-written style-E style JSON, and pushes shadow and court features into `MLNShapeSource`s when the time or viewport changes.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing, SQLite3 (system), MapLibre Native iOS 7.1.0 (SPM `https://github.com/maplibre/maplibre-gl-native-distribution`), XcodeGen (Homebrew) to generate the project.

**Spec:** `docs/specs/padel-sun-map-design.md` (Pista Sol). Input data contract: plan 1, `docs/plans/1-city-pack-pipeline.md` Task 9 (pack.sqlite tables, manifest.json, basemap.pmtiles).

Plan 3 adds WeatherKit, air quality, the full court page, filters (outdoor / lit / public), localisation (en/es/ca/uk) and App Store assets.

## Global Constraints

- iOS deployment target 27.1, iPhone only, Swift 6 language mode, bundle id `io.github.iodiot.pistasol`, team `4JQ8X9VKSU` (same as the author's other apps). App name "Pista Sol" (display name), target/product `PistaSol`.
- Style E palette (exact): land `#f3e4cb`, buildings `#e7a47c`, avenues `#fff4df`, sea/water `#8cc3cf`, parks `#b9c995`, accent `#e8613c`, building shadow `#d2a988` (opaque blend of `#b98563` at 45 % over land — shadows are drawn opaque so overlaps never darken), court in sun `#ffc53d`, court in shade `#5b7cfa`, sheet background `#fffaf0`, sheet text `#4a2f20`, secondary text `#9a7a66`. Serif typography (Georgia-like) for headings and map labels; area labels italic, letter-spaced.
- Time is shown in `Europe/Madrid` (from the pack manifest); sun maths in UTC.
- Shadow model (from the spec): length `h / tan(alt)`, direction `az + 180°`; no shadows when `alt ≤ 0`; shadow length capped at `300 m`. Building shadow polygon = convex hull of footprint vertices ∪ footprint vertices translated by the shadow vector (overestimates concave footprints slightly; labelled as estimate). Tree shadow = circle of `canopy_radius_m` translated by the shadow vector for `height_m` (plus the trunk-to-canopy hull).
- Court walls: back walls `4.0 m` full width; side walls `3.0 m` for the first `2.0 m` from each back wall; the rest of the sides is mesh and casts no shadow. Glass is opaque for shade.
- Exposure: share of a `20 × 10` sample grid on the court that lies in any shadow. `> 0.6` → shade colour, `< 0.2` → sun colour, otherwise "partly": sun colour fill with a shade-colour stroke (`#5b7cfa`, 2 pt).
- Sun in eyes for end X: the player at end X faces the net (end A faces `bearing`, end B faces `bearing + 180`); flagged when `0 < alt < 35°` and the angular difference between sun azimuth and facing ≤ `40°`. "Until" = first time, in 5-minute steps up to sunset, when the condition stops.
- Courts with `plausible = 0` (and no bearing override) or `bearing_deg = NULL` get no "sun in eyes" and no court diagram shadow; the sheet says the orientation is unknown. Indoor/covered courts show an indoor badge and no sun analysis.
- Shadows only from zoom `15`; recomputed for buildings and trees inside the visible bounds plus `150 m`; recomputation throttled to at most one per `66 ms` while scrubbing, final one on release.
- No network use in this plan. No AI-authorship mentions in commits; do not push.

## Review Focus

1. Sun below the horizon (night, early morning) — no shadows drawn, every outdoor court shows "no sun" state, no division by zero or infinite shadows.
2. Very low sun (alt 0–3°) — shadows capped at 300 m, the app stays responsive, courts mostly in shade.
3. Court with `bearing_deg = NULL` or `plausible = 0` — sheet still opens, shows "orientation unknown", no crash, no sun-in-eyes claim.
4. Panning while scrubbing — shadow updates never apply to a stale viewport out of order (last request wins).
5. Date picker on DST switch days (last Sunday of March / October) — times on the slider and in the sheet stay correct local times.

---

## File structure

```
app/
  project.yml                      # XcodeGen spec
  PistaSol/                        # app target (synchronized folder)
    PistaSolApp.swift
    AppModel.swift                 # @Observable state: date, selection, pack
    Map/
      MapView.swift                # UIViewRepresentable around MLNMapView
      MapCoordinator.swift         # sources, layers, gestures, throttling
      StyleE.swift                 # palette constants
      ShadowFeatures.swift         # PistaSolKit polygons → MLN features
      SunPathOverlay.swift         # ring around the selected court
    UI/
      TopBar.swift
      TimeControls.swift           # slider + date picker
      CourtSheet.swift
      CourtDiagram.swift
      AttributionView.swift
    Resources/
      style-e.json                 # MapLibre style, pmtiles:// source
      glyphs/<fontstack>/<range>.pbf
      Pack/                        # copied from build/barcelona by a build script
  PistaSolKit/
    Package.swift
    Sources/PistaSolKit/
      Pack/CityPack.swift          # SQLite reader
      Pack/Models.swift
      Geo/LocalProjection.swift
      Geo/Polygon.swift            # point-in-polygon, convex hull, area
      Sun/SolarPosition.swift
      Sun/SunTimes.swift
      Shadow/ShadowCaster.swift
      Shadow/CourtWalls.swift
      Shadow/CourtExposure.swift
    Tests/PistaSolKitTests/
      Fixtures/test-pack/          # pack built by the pipeline from mini.osm
      *.swift
```

---

### Task 1: PistaSolKit package and city pack reader

**Files:**
- Create: `app/PistaSolKit/Package.swift`, `Sources/PistaSolKit/Pack/Models.swift`, `Sources/PistaSolKit/Pack/CityPack.swift`, `Tests/PistaSolKitTests/CityPackTests.swift`, `Tests/PistaSolKitTests/Fixtures/test-pack/{pack.sqlite,manifest.json}`
- Create: `pipeline/tests/make_app_fixture.sh` (rebuilds the fixture pack: `uv run padelpack build test --root <tmp> --osm tests/fixtures/mini.osm --no-tiles` and copies the outputs)

**Interfaces:**
- Produces:
  - `struct GeoPoint: Hashable, Sendable { var lon: Double; var lat: Double }`
  - `struct Court: Identifiable, Sendable { id: String; clubID: String?; polygon: [GeoPoint]?; center: GeoPoint; bearingDeg: Double?; lengthM: Double?; widthM: Double?; plausible: Bool; surface: String?; lit: Bool?; indoor: Bool?; covered: Bool?; access: String?; fee: Bool?; verified: Bool }` with `var hasReliableOrientation: Bool { bearingDeg != nil && plausible }` and `var isUnderRoof: Bool { indoor == true || covered == true }`
  - `struct Club: Identifiable, Sendable { id, name, center, address, phone, website, openingHours, playtomicURL: String?…, note: [String: String]?, verified: Bool }`
  - `struct BuildingFootprint: Sendable { id: String; rings: [[GeoPoint]]  /* outer rings only */; heightM: Double; heightSource: String; isRoof: Bool }`
  - `struct TreeCanopy: Sendable { id: String; center: GeoPoint; heightM: Double; canopyRadiusM: Double }`
  - `struct PackManifest: Decodable, Sendable { city, name, version, timezone: String; bbox: [Double]; center: [Double] }`
  - `final class CityPack: Sendable { init(directory: URL) throws; let manifest: PackManifest; func courts() throws -> [Court]; func clubs() throws -> [Club]; func buildings(in bounds: GeoBounds) throws -> [BuildingFootprint]; func trees(in bounds: GeoBounds) throws -> [TreeCanopy] }`, `struct GeoBounds: Sendable { minLon, minLat, maxLon, maxLat: Double; func expanded(byMetres: Double) -> GeoBounds }`
  - WKB parsing (little-endian Polygon and MultiPolygon, 2D) inside `CityPack.swift`; the database is opened read-only (`SQLITE_OPEN_READONLY`), one connection guarded by a serial queue or actor-free mutex so `CityPack` is `Sendable`.

- [ ] **Step 1:** `swift package init --type library --name PistaSolKit` in `app/PistaSolKit`; platforms `.iOS("27.1"), .macOS("27.0")`; link `sqlite3` via `linkerSettings: [.linkedLibrary("sqlite3")]` and `import SQLite3`. Generate the fixture pack with `make_app_fixture.sh` and add `resources: [.copy("Fixtures")]` to the test target.
- [ ] **Step 2: Write failing tests (Swift Testing)**

```swift
@Test func readsManifest() throws {
    let pack = try CityPack(directory: fixturePack)
    #expect(pack.manifest.timezone == "Europe/Madrid")
}
@Test func readsCourtsIncludingNodeCourt() throws {
    let courts = try CityPack(directory: fixturePack).courts()
    #expect(courts.count == 3)
    let node = try #require(courts.first { $0.id == "node/103" })
    #expect(node.polygon == nil && node.bearingDeg == nil && !node.hasReliableOrientation)
    let roofed = try #require(courts.first { $0.id == "way/101" })
    #expect(roofed.covered == true && roofed.isUnderRoof && roofed.clubID == "way/200")
    #expect(abs(roofed.bearingDeg! - 90) < 1)
}
@Test func buildingsInBoundsUseRTree() throws {
    let b = try CityPack(directory: fixturePack).buildings(in: GeoBounds(minLon: 2.1500, minLat: 41.4000, maxLon: 2.1502, maxLat: 41.4001))
    #expect(b.map(\.id) == ["way/300"] && b[0].isRoof && b[0].rings[0].count >= 4)
}
@Test func missingDirectoryThrows() { #expect(throws: (any Error).self) { try CityPack(directory: URL(filePath: "/nope")) } }
```

- [ ] **Step 3:** `cd app/PistaSolKit && swift test` → FAIL (types missing). **Step 4:** Implement. **Step 5:** `swift test` → PASS.
- [ ] **Step 6:** Commit `PistaSolKit: city pack reader`.

---

### Task 2: Sun position and sun times

**Files:**
- Create: `Sources/PistaSolKit/Sun/SolarPosition.swift`, `Sources/PistaSolKit/Sun/SunTimes.swift`, `Tests/PistaSolKitTests/SunTests.swift`

**Interfaces:**
- Produces: `struct SunPosition: Sendable { azimuthDeg: Double /* 0 = N, clockwise */; altitudeDeg: Double /* geometric, no refraction */ ; var isUp: Bool { altitudeDeg > 0 } }`, `func sunPosition(at date: Date, lat: Double, lon: Double) -> SunPosition` (NOAA solar position algorithm), `struct SunTimes: Sendable { sunrise: Date?; sunset: Date?; goldenHourStart: Date? /* alt crosses 6° descending */ }`, `func sunTimes(on day: Date, lat: Double, lon: Double, timeZone: TimeZone) -> SunTimes` (by 1-minute search on the local day, apparent sunrise/sunset at altitude `-0.833°`).

- [ ] **Step 1: Failing tests** — reference values computed with `astral` for Barcelona (41.3874, 2.1686), tolerance 0.5°:

| UTC | azimuth | altitude |
|---|---|---|
| 2026-06-21 12:00 | 185.09 | 71.99 |
| 2026-12-21 09:00 | 140.40 | 14.23 |
| 2026-03-20 17:00 | 260.21 | 10.98 |
| 2026-09-15 06:00 | 89.95 | 4.49 |

and sunrise/sunset UTC (±2 min): 2026-06-21 → 04:18 / 19:28; 2026-12-21 → 07:14 / 16:24. Plus: at 2026-12-21 23:00 UTC `isUp == false`; `sunTimes` for 2026-03-29 (DST start) returns sunrise/sunset on that local day (Review Focus 5).
- [ ] **Step 2:** `swift test` → FAIL. **Step 3:** Implement. **Step 4:** PASS.
- [ ] **Step 5:** Commit `PistaSolKit: solar position and sun times`.

---

### Task 3: Local projection, polygon helpers and shadow casting

**Files:**
- Create: `Sources/PistaSolKit/Geo/LocalProjection.swift`, `Sources/PistaSolKit/Geo/Polygon.swift`, `Sources/PistaSolKit/Shadow/ShadowCaster.swift`, `Sources/PistaSolKit/Shadow/CourtWalls.swift`, `Tests/PistaSolKitTests/ShadowTests.swift`

**Interfaces:**
- Consumes: `GeoPoint`, `BuildingFootprint`, `TreeCanopy`, `SunPosition`, `Court`.
- Produces:
  - `struct LocalPoint: Sendable { x: Double /* east m */; y: Double /* north m */ }`, `struct LocalProjection: Sendable { init(origin: GeoPoint); func project(_ p: GeoPoint) -> LocalPoint; func unproject(_ p: LocalPoint) -> GeoPoint }` (equirectangular around origin; error < 0.1 % within 5 km).
  - `func convexHull(_ points: [LocalPoint]) -> [LocalPoint]`, `func contains(_ polygon: [LocalPoint], _ p: LocalPoint) -> Bool`, `func area(_ polygon: [LocalPoint]) -> Double`.
  - `func shadowVector(heightM: Double, sun: SunPosition) -> LocalPoint?` (nil when `!sun.isUp`; length capped at 300 m; direction `az + 180°`).
  - `func shadowPolygon(footprint: [LocalPoint], heightM: Double, sun: SunPosition) -> [LocalPoint]?`, `func treeShadowPolygon(center: LocalPoint, heightM: Double, radiusM: Double, sun: SunPosition) -> [LocalPoint]?` (circle approximated by 16 points).
  - `func courtWallSegments(court: Court, projection: LocalProjection) -> [(a: LocalPoint, b: LocalPoint, heightM: Double)]` using the wall constants above; returns `[]` when `!court.hasReliableOrientation`. Wall shadow = hull of the segment and its translation.

- [ ] **Step 1: Failing tests** —
  - projecting `(2.1686, 41.3874)` with itself as origin gives `(0,0)`; a point 0.001° north is ~111.1 m north (±0.5 m); `unproject(project(p))` round-trips within 1e-9°.
  - `shadowVector(heightM: 10, sun: (az 180, alt 45))` ≈ `(0, -10)`; `(az 90, alt 45)` ≈ `(-10, 0)`; `alt 0.5°` → length exactly 300; `alt -1` → nil (Review Focus 1, 2).
  - a 10 × 10 m square footprint, height 10, sun az 180 alt 45: shadow polygon area ≈ 200 m² (±1) and contains `(5, -5)` but not `(5, -15)`.
  - a north–south court (bearing 0): walls are 2 back walls of 10 m at 4 m plus 4 side pieces of 2 m at 3 m; a court with `bearingDeg = nil` returns `[]`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS.
- [ ] **Step 5:** Commit `PistaSolKit: projection, polygons and shadow casting`.

---

### Task 4: Court exposure and sun in eyes

**Files:**
- Create: `Sources/PistaSolKit/Shadow/CourtExposure.swift`, `Tests/PistaSolKitTests/ExposureTests.swift`

**Interfaces:**
- Consumes: Task 2 and 3 functions.
- Produces:
  - `enum Exposure: Sendable, Equatable { case sun, partly, shade, noSun, underRoof, unknown }`
  - `struct CourtSunState: Sendable { exposure: Exposure; shadedShare: Double; sunInEyes: CourtEnd?; sunInEyesUntil: Date? }`, `enum CourtEnd: String, Sendable { case a = "A", b = "B" }`
  - `struct ShadowScene: Sendable { init(buildings: [BuildingFootprint], trees: [TreeCanopy], origin: GeoPoint); func shadows(sun: SunPosition) -> [[LocalPoint]] }` (building + tree shadows, plus footprints themselves so a court inside a building footprint counts as shaded).
  - `func courtSunState(court: Court, scene: ShadowScene, at date: Date, sunset: Date?) -> CourtSunState` — grid sampling 20 × 10 inside the court rectangle (from polygon, or from centre+bearing when the polygon is missing), wall shadows included; `noSun` when the sun is down; `underRoof` when `court.isUnderRoof`; `unknown` when no polygon and no reliable orientation.
  - `func sunInEyes(court: Court, sun: SunPosition) -> CourtEnd?`.
  - `func dayProfile(court: Court, scene: ShadowScene, day: Date, timeZone: TimeZone, step: TimeInterval = 900) -> [(Date, Exposure)]` for the sheet timeline.

- [ ] **Step 1: Failing tests** —
  - open court (no buildings), sun az 200 alt 40 → `.sun`, `shadedShare < 0.2`.
  - a 30 m tall building directly south of the court, sun az 180 alt 30 → `.shade`.
  - sun down → `.noSun`, `sunInEyes == nil` (Review Focus 1).
  - `covered == true` → `.underRoof`.
  - court bearing 90 (A west, B east), sun az 270 alt 15: player at B faces west → `sunInEyes == .b`; sun az 270 alt 50 → nil; sun az 90 alt 10 → `.a`.
  - `sunInEyesUntil` for B on 2026-03-20 at 16:30 UTC is a time before sunset and on a 5-minute boundary.
  - court with `plausible == false` and polygon present → exposure computed, `sunInEyes == nil` (Review Focus 3).
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS.
- [ ] **Step 5:** Commit `PistaSolKit: court exposure and sun in eyes`.

---

### Task 5: App project, MapLibre and the style-E basemap

**Files:**
- Create: `app/project.yml`, `app/PistaSol/PistaSolApp.swift`, `app/PistaSol/AppModel.swift`, `app/PistaSol/Map/MapView.swift`, `app/PistaSol/Map/MapCoordinator.swift`, `app/PistaSol/Map/StyleE.swift`, `app/PistaSol/Resources/style-e.json`, `app/PistaSol/Resources/glyphs/…`, `app/scripts/copy-pack.sh`
- Modify: `.gitignore` (`app/PistaSol/Resources/Pack/`, `*.xcuserstate`, `DerivedData/`)

**Interfaces:**
- Consumes: `CityPack`.
- Produces: `@Observable @MainActor final class AppModel { let pack: CityPack; var date: Date; var selectedCourtID: String?; var courts: [Court]; var clubs: [Club]; var timeZone: TimeZone }`; `struct MapView: UIViewRepresentable` (binds to `AppModel`); `MapCoordinator: NSObject, MLNMapViewDelegate`.

- [ ] **Step 1:** `brew install xcodegen`. `project.yml`: app target `PistaSol` (iOS 27.1, iPhone only, Swift 6, bundle id and team from Global Constraints), local package `PistaSolKit`, SPM package MapLibre `maplibre-gl-native-distribution` from `7.1.0`, pre-build script `scripts/copy-pack.sh` that copies `../build/barcelona/{pack.sqlite,manifest.json,basemap.pmtiles}` into `PistaSol/Resources/Pack/` (fails the build with a clear message if missing). `xcodegen generate`.
- [ ] **Step 2:** Glyphs: bundle Latin glyph PBFs (ranges `0-255`, `256-511`, `512-767`, `768-1023`, `7680-7935`, `8192-8447`) for a serif under the SIL Open Font License (Noto Serif Regular, Italic, Bold). Produce them with an open glyph tool (e.g. `fontnik`/`build_pbf_glyphs` run via npx/cargo, or the openmaptiles fonts generator); check the licence file in and reference it in the attribution screen.
- [ ] **Step 3:** `style-e.json`: version 8; source `basemap` `{"type":"vector","url":"pmtiles://file://{PACK}/basemap.pmtiles"}` with `{PACK}` replaced at runtime by the bundle path; `glyphs` = `file://{GLYPHS}/{fontstack}/{range}.pbf`; layers in order: background land, `landuse`, `park`, `water` (incl. `class=sea`), `road` (major wider, `#fff4df`; minor from z13), placeholder for shadows (`shadow-anchor`, an empty background layer id used as insertion point), `building` fill `#e7a47c` from z13, `pitch` from z14, `place` labels serif italic letter-spaced. Colours exactly from Global Constraints.
- [ ] **Step 4:** `MapView` loads the style URL from a temp copy with paths substituted; initial camera at the manifest centre, zoom 13; rotation enabled; pitch disabled; attribution button hidden (custom attribution screen in Task 8); compass on.
- [ ] **Step 5: Verify:** `xcodebuild -project app/PistaSol.xcodeproj -scheme PistaSol -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build` → `BUILD SUCCEEDED`; launch on the simulator, screenshot at zoom 13 and 16: warm palette, sea turquoise, Eixample chamfered blocks visible, labels in serif. Save screenshots under `docs/screenshots/plan2/`.
- [ ] **Step 6:** Commit `App: project, MapLibre and the style-E basemap`.

---

### Task 6: Courts and live shadows on the map

**Files:**
- Create: `app/PistaSol/Map/ShadowFeatures.swift`, `app/PistaSol/Map/SunPathOverlay.swift`
- Modify: `MapCoordinator.swift`, `AppModel.swift`
- Test: `app/PistaSolKit/Tests/PistaSolKitTests/ShadowSceneTests.swift` (scene caching logic lives in PistaSolKit)

**Interfaces:**
- Consumes: `ShadowScene`, `courtSunState`, `sunPosition`, `CityPack.buildings(in:)`, `CityPack.trees(in:)`.
- Produces:
  - In PistaSolKit: `final class ShadowSceneCache: @unchecked Sendable { init(pack: CityPack); func scene(for bounds: GeoBounds) throws -> ShadowScene }` — reuses the last scene when the new bounds are inside the cached bounds (which are fetched with a `300 m` margin).
  - In the app: `MapCoordinator.refresh(date:)` computing on a background task, applying results on the main actor only if its request id is the latest (Review Focus 4); sources `shadows` (fill `#d2a988`, inserted below `building`), `courts` (fill by `exposure`: sun/partly/shade/noSun grey `#c9b9a6`/underRoof hatched-look grey `#b8b0a8`, stroke white 1 pt; selected court stroke accent 2 pt), `court-labels` hidden below z16.
  - `SunPathOverlay`: for the selected court, a `MLNShapeSource` with a dashed circle (radius 45 m), the sun's arc for the day (points every 15 min while up, placed on the circle by azimuth and pulled inward by altitude), hour ticks with labels every 2 h, current sun dot, a north mark — all in accent `#e8613c`.
- [ ] **Step 1: Failing test** for `ShadowSceneCache`: a second request with bounds inside the first returns the same scene instance (`===`); bounds outside trigger a new fetch.
- [ ] **Step 2:** FAIL → implement → PASS (`swift test`).
- [ ] **Step 3:** Wire map layers; tapping a court selects it (feature query on `courts` layer), tapping empty map deselects.
- [ ] **Step 4: Verify on simulator:** zoom 16 over Eixample at 2026-12-21 10:00 local: shadows point north-west; at 16:00 they point north-east; at 20:00 none and courts grey (Review Focus 1). Screenshot each into `docs/screenshots/plan2/`. Measure refresh time with `os_signpost` around compute + apply; record the median for a z16 viewport in the commit message (target < 66 ms on the simulator).
- [ ] **Step 5:** Commit `App: courts by exposure and live shadows`.

---

### Task 7: Time controls and top bar

**Files:**
- Create: `app/PistaSol/UI/TopBar.swift`, `app/PistaSol/UI/TimeControls.swift`
- Modify: `AppModel.swift`, `PistaSolApp.swift`

**Interfaces:**
- Consumes: `AppModel`, `sunTimes`.
- Produces: `AppModel.setTime(minutesFromMidnight:)`, `AppModel.setDay(_:)`, `AppModel.isScrubbing`; slider range from local sunrise − 30 min (or 06:00 if earlier) to 22:00 local; track gradient from `dayProfile` of the selected court when one is selected, otherwise from sun altitude (blue at night, gold at day).
- Top bar: pill "Barcelona ▾" with court count (city picker sheet lists only Barcelona) and accent chip "☀ HH:MM" that opens a graphical `DatePicker` for the day; "Now" button resets.
- [ ] **Step 1: Failing test (PistaSolKit):** `localDayRange(day:timeZone:)` on 2026-03-29 and 2026-10-25 in `Europe/Madrid` returns 23 h and 25 h days; slider minute ↔ `Date` conversion round-trips on both (Review Focus 5). Put the helper in `Sources/PistaSolKit/Sun/SunTimes.swift`.
- [ ] **Step 2:** FAIL → implement → PASS.
- [ ] **Step 3:** Build UI; scrubbing sets `isScrubbing` so the coordinator throttles at 66 ms and refreshes once more on release.
- [ ] **Step 4: Verify on simulator** by scrubbing from 08:00 to 21:00: shadows follow without visible stalls; screenshot.
- [ ] **Step 5:** Commit `App: time slider, date picker and top bar`.

---

### Task 8: Court sheet, night look and attribution

**Files:**
- Create: `app/PistaSol/UI/CourtSheet.swift`, `app/PistaSol/UI/CourtDiagram.swift`, `app/PistaSol/UI/AttributionView.swift`
- Modify: `MapCoordinator.swift` (night look), `AppModel.swift`

**Interfaces:**
- Consumes: `courtSunState`, `dayProfile`, `sunTimes`, `Club`, `Court`.
- Produces:
  - `CourtSheet` (detents: compact ≈ 210 pt like the mockup, and large): club name (or "Padel court" when unnamed) + court facts line ("Outdoor · glass walls · faces 52° NE", or "Indoor", "Orientation unknown"); `CourtDiagram` (SwiftUI `Canvas`, 2:1 court, net, service lines at 6.95 m, ends A/B, shadow polygons clipped to the court from the same `ShadowScene`, sun direction marker); time large; "sun 14° · WSW"; "B: sun in eyes until 19:10" in accent; sunrise/sunset/golden hour line; buttons Directions (Apple Maps URL), Website, Call, Find on Playtomic (club URL if known, else a Playtomic search URL with the club name) — buttons hidden when data is missing. Weather row is a placeholder reserved for plan 3 and not shown.
  - Night look: when the sun is down at the chosen time, the map applies a darkening overlay (`#1d2440` at 35 %) under labels and courts; lit courts (`lit == true`) get a small light icon.
  - `AttributionView` (from the top-bar menu): OpenStreetMap contributors (ODbL), Open Data BCN (CC BY 4.0), MapLibre, font licence; sources list read from the manifest.
- [ ] **Step 1: Failing test (PistaSolKit):** `courtFactsLine(court:)` returns `"Outdoor · faces 90° E"` for the fixture court `way/102`, `"Covered"` for `way/101`, `"Orientation unknown"` for `node/103`; `compassName(90) == "E"`, `compassName(52) == "NE"`, `compassName(247) == "WSW"`.
- [ ] **Step 2:** FAIL → implement in `Sources/PistaSolKit/Shadow/CourtExposure.swift` (or a new `Text.swift`) → PASS.
- [ ] **Step 3:** Build the sheet and attribution UI.
- [ ] **Step 4: Verify on simulator:** select a plausible outdoor court at 18:30 on 2026-06-15: sheet shows a shadow on the diagram and a sun-in-eyes line; select a `plausible = 0` court: "Orientation unknown", no crash (Review Focus 3); select at 23:00: night look and "No sun". Screenshots into `docs/screenshots/plan2/`.
- [ ] **Step 5:** Commit `App: court sheet, night look and attribution`.
