# Pista Sol — design

App name: **Pista Sol** (Spanish/Catalan "pista" = court, padel or tennis; "sol" = sun), chosen 2026-12-10 over the earlier "Solombra". App Store search (ES store) found no app with that exact name, but 34 results share the words, so search visibility needs a strong subtitle, e.g. "Sun & shade on padel and tennis courts". Trademark and domain not checked. Date: 2026-12-10.

## Intent

An iPhone app for padel players in Barcelona. A map shows every padel court in the city. For any court, at any time and date, the player sees where the sun falls on that court: which half is in shade, which side gets the sun in the eyes and until when, plus the weather for that hour and everything else open data can tell about the court and its club. The point is to choose where and when to play (and which side to pick) without surprises from the sun, heat, wind or rain.

The map itself is a showpiece: a hand-drawn-looking, warm Mediterranean map where buildings cast live shadows that move as you scrub the time. It must not look like a stock Apple/Google map or a default SwiftUI list app.

Barcelona only at launch; the architecture must let new cities be added as data, without code changes.

## Goals

- Map of all padel courts in Barcelona, grouped into clubs.
- Time slider and date picker; the whole map (building shadows, court colours) reflects the chosen moment. Any day of the year, so season is covered by picking a date.
- Per-court sun analysis at the chosen moment: share of the court in shadow, shadow drawn on a court diagram, which end (A/B) faces the sun, "sun in eyes until HH:MM", sunrise/sunset/golden hour.
- Hourly weather for the court location: temperature and feels-like, wind and gusts with direction, chance and amount of rain, UV index, humidity, cloud cover.
- Everything else open sources give (see Data), including air quality, pollen, transit nearby, court surface/lighting/indoor, club contacts and hours.
- Outbound buttons: directions (Apple Maps), club website/phone, "Find on Playtomic" (a link only).
- City = data pack. Adding a city means running the pipeline for it and shipping a new pack.
- Ship on the App Store (same as the author's other apps), so club data must be clean, not raw OSM.

## Non-goals (v1)

- Booking inside the app, accounts, reviews, finding partners, chat.
- Android, iPad-specific layouts, web.
- Cities other than Barcelona (the pipeline supports them; none are shipped).

## Anti-goals

- A stock-looking map or default system-styled UI. If it looks like Apple Maps with pins, it failed.
- Scraping Playtomic or any club booking system. Only public links.
- Fetching OpenStreetMap live from the phone (slow, rate-limited, unreliable).
- Claiming precision we don't have: shadows from estimated heights and "court dries by" estimates are labelled as estimates.

## Constraints and known facts

- Platform: iOS, Swift, SwiftUI for app UI. iPhone only.
- Map engine: MapLibre Native (iOS) with a fully custom style. Shadows are our own layer, computed on device.
- OSM recon on 2026-12-10: 159 objects with `sport~padel` inside Barcelona (admin_level 8): 156 `leisure=pitch` (141 ways, 11 relations, 7 nodes), 2 `sports_centre`. Only 11 have a `name`; 73 have `access`, 36 `surface`, 30 `lit`; `covered`/`indoor` almost never tagged. Ways give the court polygon, so orientation is computable.
- Building heights: in a central Eixample box (41.385–41.400 N, 2.155–2.175 E) 1692 of 3105 OSM buildings have `building:levels`, 27 have `height`. Spain's cadastre (Catastro INSPIRE buildings) publishes floors above ground per building as open data; to be verified and used to fill gaps.
- Timezone Europe/Madrid; all times local.
- Languages (decided): English (base), Spanish, Catalan, Ukrainian, from v1. UI strings via String Catalogs. Club data in the pack is language-neutral where possible (opening hours as structured OSM `opening_hours`, rendered per locale); free-text fields in `overrides.json` (notes, descriptions) are keyed by language with English fallback. Map labels show local names (Catalan/Spanish as in OSM `name`).

## Approaches considered

Map rendering (decided with the author):

1. **MapLibre Native with a custom style + an on-device shadow layer — chosen.** Gestures, zoom, labels and tiling come for free; the style can be anything; real building footprints give the chamfered Eixample blocks naturally. Shadows are computed for the visible area when the time changes and pushed into a map layer. Trade-off: shadows are switched off at low zoom for performance.
2. Own Metal map engine. Maximum freedom and the smoothest shadows (in a shader), but gestures, labels, tiling would take weeks before the first usable screen.
3. 3D scene (RealityKit/SceneKit) with real lighting. Real shadows for free and a game feel, but loses the flat illustrated style the author picked and is heavy on battery.

Stack (decided): Swift / iPhone only, over React Native or Flutter. Custom drawing is possible on all of them; native gives the smoothest shadow scrubbing, WeatherKit and widgets without workarounds, and it is the author's existing stack. Android is not needed at launch.

Data (one sensible way): a city pack built offline by a pipeline on the Mac, shipped to the app; only weather and air quality are fetched live. Live OSM queries from the phone were rejected (see Anti-goals).

Visual style (decided from four mockups): hybrid "E" — see below.

## Visual style "E" (decided)

The author picked a hybrid of three concepts.

- **Warm Mediterranean palette (from A):** cream land `#f3e4cb`, terracotta building blocks `#e7a47c`, light avenues `#fff4df`, turquoise sea `#8cc3cf`, sage parks/hills `#b9c995`, accent `#e8613c`. Serif typography (Georgia-like) for labels and headings; italic, letter-spaced area labels (EIXAMPLE, MONTJUÏC, MAR MEDITERRÀNIA).
- **Live shadows (from D):** buildings cast shadows in a darker warm tone (`#b98563`, semi-transparent) according to the real sun at the chosen moment. Courts are coloured by sun exposure: golden `#ffc53d` when mostly in sun, blue `#5b7cfa` when mostly in shade.
- **Sun path (from C):** around the selected court, a dashed circle with the sun's arc for the chosen date, hour ticks, a north mark and the current sun position, in the accent colour.
- **Night:** after sunset the map darkens (my call; no separate theme). Courts then show lit/unlit if known.
- **Court sheet:** bottom sheet with club and court name, a court diagram (20×10 m, net, service lines, ends labelled A and B) with the shadow drawn on it, a sun indicator, the time large, sun altitude/direction, weather line, "B: sun in eyes until 19:10", and a time slider whose track shows sun/shade over the day.
- Top bar: city picker pill ("Barcelona ▾", court count) and a time chip ("☀ 18:30") that opens the date/time picker.

## Data

### City pack (built offline)

A pipeline (Python, my call) produces one versioned pack per city:

- **Basemap vector tiles** for the custom MapLibre style (built from an OSM extract, e.g. with Planetiler or tilemaker), stored offline in the pack.
- **Buildings** for shadows: footprint polygons + height in metres + height source (`osm_height`, `osm_levels`, `catastro_floors`, `default`). Levels → metres at 3.2 m/level (my call). Buildings without any height get a default and are marked as estimated.
- **Courts:** polygon, centroid, long-axis bearing (orientation), size check against 20×10 m, surface, lit, indoor/covered, access, fee, OSM id. Court nodes without a polygon get orientation from overrides or are shown without sun analysis.
- **Clubs:** courts grouped by containment in `leisure=sports_centre`/`club`/`sports_hall` areas, otherwise by clustering within ~60 m; name, address, phone, website, opening hours, Playtomic URL if known.
- **Transit nearby:** metro/bus/tram stops from OSM; Bicing station locations (from the city's public GBFS feed); parking from OSM.
- **Overrides file** in the repo per city (`cities/barcelona/overrides.json`), edited by hand, applied last: names, indoor flags, opening hours, Playtomic links, hidden/merged courts, orientation fixes. This is how "clean data for the App Store" is achieved.
- **Data clean-up (my call):** done by us in `overrides.json`, checked against the club's own website and the ICGC open orthophotos (CC BY 4.0) for roofs/covers. Never copied from Google Maps or Playtomic pages (licence). Each court carries a `verified` flag. Unverified courts still show, with an "unverified" badge; when indoor/covered is unknown, the sun analysis is shown with a "may be covered" note. Launch does not wait for every court, but every club with a name in the app must be verified.
- **Trees (my call):** street and park trees from Barcelona's open tree inventory (Open Data BCN) if it gives size or species we can map to a canopy estimate; canopy as a circle with estimated height, labelled as estimated. If the inventory has nothing usable, trees are left out and the sheet says shade from trees is not counted. Terrain/slopes are ignored in v1 (courts are flat; hill shading only matters at very low sun).
- Barcelona's pack is bundled in the app for v1 (my call). Download-on-demand comes with the second city.

### Live data (in the app)

- **WeatherKit:** hourly forecast for the club location, up to the WeatherKit horizon (about 10 days); for dates further out, show sun only and say weather is not available yet. Past dates show sun only (my call).
- **Rain note (my call):** v1 shows only "rained X h ago (Y mm)" for outdoor courts from recent WeatherKit history; a real drying model ("court dry by") is v2.
- **Open-Meteo Air Quality:** AQI and pollen (European model). Free, no key; cache per club per hour.
- Attribution screen for OSM (ODbL), Catastro, Open-Meteo, WeatherKit (Apple's required attribution).

## Sun and shadow model

- Sun position on device (NOAA/SPA-class algorithm) from date, time, latitude, longitude.
- Building shadow: for sun altitude α and azimuth A, shadow length `L = h / tan α`, direction `A + 180°`. Shadow polygon = union of the footprint and its translation, built per edge (works for concave footprints). No shadows when α ≤ 0; cap L for very low sun.
- Court walls: padel enclosures are 4 m at the ends (3 m glass + 1 m mesh) and step down along the sides (glass then mesh); treated as shadow casters at these heights. Glass is treated as opaque for shade (my call; label it "wall shade").
- Court exposure = share of the court polygon covered by the union of building and wall shadows → sun / partly / shade colour.
- "Sun in eyes" for end X: the player at end X faces the net; flag it when the sun's azimuth is within ±40° of that facing direction and α < 35° (thresholds my call, tune in testing). The sheet reports the end and the time the condition ends.
- Indoor courts: no sun analysis, shown with an indoor badge.
- Shadow layer only from zoom ~15 up; computed for buildings in the viewport plus a margin; recomputed on time change, throttled so scrubbing stays smooth (target: no visible stutter on an iPhone from the last three years).

## App structure

- One main screen: the map, top bar, court bottom sheet. Tapping a court selects it, shows the sun path and opens the sheet; tapping a club selects its courts.
- Sheet expands to a full court page: sun timeline for the day, hourly weather list, air/pollen, court facts, club info and hours, transit nearby, buttons (Directions, Website, Call, Find on Playtomic).
- Time: defaults to now; slider covers sunrise–22:00 (lit courts play later); date picker for any day.
- City picker exists from day one but lists only Barcelona.
- Filters (my call, small): outdoor only, lit only, public only.

## Repository

- `app/` Xcode project (SwiftUI + MapLibre Native via SPM).
- `pipeline/` Python scripts that build a city pack from OSM extracts and Catastro.
- `cities/<city>/` city config (bbox, admin area, timezone) and `overrides.json`.
- Specs under `docs/specs/`, plans under `docs/plans/`.

## Pricing (decided 2026-12-10)

The app is free: no ads, no subscription, no in-app purchases. Open-Meteo's free (non-commercial) tier is therefore acceptable for air quality and pollen; WeatherKit stays the weather source.

## Weather and amenities in the court card (decided 2026-12-10)

- **Compact card**, under the time: temperature and feels-like; wind speed, direction arrow and gusts; chance of rain; then the sun-in-eyes line. A yellow warning chip appears only when something affects play: gusts ≥ 30 km/h ("Windy: lobs drift"), rain chance ≥ 40 %, rain in the last 3 h ("Rained 2 h ago — court may be wet"), UV index ≥ 8, temperature ≥ 32 °C.
- **Expanded card** (drag up): an hourly strip for the day (court sun/partly/shade/night, weather icon and temperature, wind, rain chance) with a hint above it: "Best time today: 20:00–21:30 — shade, 21°, light wind" (court in shade or partly, no rain, gusts below 30, inside opening hours when known). Below: air quality and pollen, club amenities, opening hours, buttons.
- **Amenities:** from OSM, everything within 150 m of the club (car and bike parking, Bicing, metro/bus/tram stops, cafés, restaurants, bars, drinking water, toilets, fitness, EV charging, sports shops) with count and nearest distance; on-site facilities that OSM rarely has (showers, lockers, changing rooms, racket rental, café on site) come from the club's own website during the manual data pass, via overrides.
- Beyond the WeatherKit forecast horizon only the sun is shown. Apple Weather attribution (mark + legal link) is shown wherever weather appears.

## Search and location (decided 2026-12-10)

- Search courts and clubs by name (and address), accent-insensitive, from the top bar; results fly the map to the court and select it.
- "Where am I": with when-in-use location permission the map shows the user's position, a button recentres on it, and the search sheet lists the nearest courts with distances. Without permission the nearby list is measured from the map centre.

## Left to the builder

- MapLibre style JSON details, tile build tool, exact pack format (PMTiles/MBTiles + GeoJSON/SQLite), as long as the app works offline for map and courts.
- How shadows reach MapLibre (updating a GeoJSON source vs a custom Metal layer), chosen by measurement.
- Sun algorithm implementation, geometry library, caching strategy.
- Sheet and court-page layout details within the style above.
