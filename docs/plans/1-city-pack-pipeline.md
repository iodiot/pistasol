# City Pack Pipeline Implementation Plan (plan 1 of 3)

**Goal:** A command `uv run padelpack build barcelona` that turns open data into a versioned, offline Barcelona city pack (courts, clubs, buildings with heights, trees, transit, basemap tiles) that the iPhone app (plan 2) reads.

**Architecture:** A Python package in `pipeline/` reads a Geofabrik OSM extract with pyosmium, clips to the city boundary, derives courts/clubs/buildings/transit, adds Barcelona open data (trees, Bicing), applies hand-written overrides, and writes `pack.sqlite` (with R*Tree indexes) + `basemap.pmtiles` + `manifest.json`. All geometry work happens in the metric CRS EPSG:25831 and is stored in WGS84.

**Tech Stack:** Python 3.12 (uv), pyosmium, shapely 2, pyproj, requests, pytest; tilemaker (Homebrew) for vector tiles.

**Spec:** `docs/specs/padel-sun-map-design.md`

Plans 2 (app: map, style E, sun and shadows) and 3 (live weather/air, court page, localisation, polish) follow once this pack exists.

## Global Constraints

- City = data. Nothing Barcelona-specific in code; everything city-specific lives in `cities/barcelona/city.json` and `cities/barcelona/overrides.json`.
- Sources allowed: OSM (ODbL), Catastro INSPIRE (open), Open Data BCN (CC BY 4.0), ICGC orthophotos (CC BY 4.0) for manual checks, clubs' own websites for manual checks. Never Google Maps or Playtomic content.
- Every derived value that is an estimate carries its source (`height_source`, `canopy_source`) so the app can label it.
- Levels → metres: `3.2` m per level. Default building height when nothing is known: `12.0` m, source `default`.
- Court nominal size `20 × 10` m; a polygon is a plausible court if its long side is 16–25 m and short side 8–13 m.
- Club grouping: containment in `leisure=sports_centre|club|sports_hall` or `club=sport` areas, else clustering of court centroids within `60` m.
- Coordinates stored as WGS84 lon/lat, 7 decimals. Timezone in manifest: `Europe/Madrid`.
- Language: `name` fields stay as in OSM; free-text override fields are `{ "en": ..., "es": ..., "ca": ..., "uk": ... }` with `en` required.
- No AI-authorship mentions or co-author trailers in commits. Do not push.

## Review Focus

1. A court mapped as a node (no polygon) — exported with `bearing_deg = null` and `polygon = null`, never dropped, never crashes the build.
2. Messy OSM numbers (`height="15 m"`, `"12;15"`, `building:levels="3.5"`, `"ground"`) — parsed when sensible, otherwise ignored and the next source is used.
3. Objects inside the bbox but outside the city boundary (L'Hospitalet, Badalona) — excluded.
4. Overrides that name an OSM id no longer in the data — the build continues and the report lists the stale override.
5. A court under a building/roof but untagged — detected as `indoor = true` (building) or `covered = true` (`building=roof`) by footprint overlap ≥ 50 %, otherwise `null`, never `false` without evidence.

---

## File structure

```
pipeline/
  pyproject.toml
  padelpack/
    __init__.py
    cli.py          # `padelpack fetch|build|report <city>`
    city.py         # CityConfig loading
    geo.py          # CRS transforms, bearing, rectangle fit
    numbers.py      # tolerant parsing of OSM numeric tags
    osm.py          # pyosmium handler → raw features
    courts.py       # Court records, indoor detection
    clubs.py        # grouping courts into clubs
    heights.py      # building height resolution
    trees.py        # Open Data BCN trees → canopies
    transit.py      # stops, Bicing, parking
    overrides.py    # apply overrides.json
    pack.py         # write pack.sqlite + manifest.json
    tiles.py        # run tilemaker → basemap.pmtiles
    report.py       # review report (markdown)
  tilemaker/
    config.json
    process.lua
  tests/
    fixtures/mini.osm   # hand-made OSM XML used across tests
    test_*.py
cities/barcelona/
  city.json
  overrides.json
```

`build/` and `data/` (downloads) are git-ignored.

---

### Task 1: Project skeleton, city config, numeric parsing

**Files:**
- Create: `pipeline/pyproject.toml`, `pipeline/padelpack/__init__.py`, `pipeline/padelpack/city.py`, `pipeline/padelpack/numbers.py`, `cities/barcelona/city.json`, `cities/barcelona/overrides.json`
- Modify: `.gitignore` (add `build/`, `data/`, `.venv/`)
- Test: `pipeline/tests/test_city.py`, `pipeline/tests/test_numbers.py`

**Interfaces:**
- Produces:
  - `CityConfig(id: str, name: str, osm_extract_url: str, boundary_relation_id: int, bbox: tuple[float,float,float,float], timezone: str, sources: dict[str, str])`, `load_city(city_id: str, root: Path) -> CityConfig`
  - `parse_metres(value: str | None) -> float | None`, `parse_levels(value: str | None) -> float | None`

- [ ] **Step 1:** `brew install uv tilemaker`; `cd pipeline && uv init --package --python 3.12 padelpack` layout adjusted to the tree above; deps `osmium shapely pyproj requests`; dev dep `pytest`; console script `padelpack = "padelpack.cli:main"`.
- [ ] **Step 2:** Write `cities/barcelona/city.json`:

```json
{
  "id": "barcelona",
  "name": "Barcelona",
  "osm_extract_url": "https://download.geofabrik.de/europe/spain/cataluna-latest.osm.pbf",
  "boundary_relation_id": 347950,
  "bbox": [2.05, 41.31, 2.24, 41.47],
  "timezone": "Europe/Madrid",
  "sources": {
    "trees_csv": "https://opendata-ajuntament.barcelona.cat/data/dataset/27b3f8a7-e536-4eea-b025-ce094817b2bd/resource/23124fd5-521f-40f8-85b8-efb1e71c2ec8/download",
    "bicing_station_information": "https://api.bsmsa.eu/ext/api/bsm/gbfs/v2/en/station_information",
    "catastro_buildings_atom": "https://www.catastro.hacienda.gob.es/INSPIRE/buildings/08/ES.SDGC.BU.atom_08.xml"
  }
}
```

Verify `boundary_relation_id` (Barcelona, admin_level 8) and the Bicing GBFS URL by fetching them once; fix the values if they differ. `overrides.json` starts as `{"courts": {}, "clubs": {}, "hide": [], "merge_clubs": []}`.

- [ ] **Step 3: Write failing tests**

```python
def test_load_city():
    c = load_city("barcelona", REPO_ROOT)
    assert c.timezone == "Europe/Madrid" and c.bbox[0] < c.bbox[2]

@pytest.mark.parametrize("raw,expected", [
    ("15", 15.0), ("15 m", 15.0), ("15.5m", 15.5), ("12;15", 15.0),
    ("50 ft", 15.24), ("", None), (None, None), ("tall", None), ("-3", None)])
def test_parse_metres(raw, expected):
    assert parse_metres(raw) == (pytest.approx(expected) if expected is not None else None)

@pytest.mark.parametrize("raw,expected", [("4", 4.0), ("3.5", 3.5), ("2;5", 5.0), ("ground", None), ("0", None), ("120", None)])
def test_parse_levels(raw, expected):
    assert parse_levels(raw) == (pytest.approx(expected) if expected is not None else None)
```

Rules: multiple values separated by `;` → max; feet converted; non-positive → None; levels > 60 → None.

- [ ] **Step 4:** Run `cd pipeline && uv run pytest -q` → FAIL; implement; run → PASS.
- [ ] **Step 5:** Commit `Pipeline skeleton, city config, OSM number parsing`.

---

### Task 2: Geometry helpers

**Files:**
- Create: `pipeline/padelpack/geo.py`
- Test: `pipeline/tests/test_geo.py`

**Interfaces:**
- Produces:
  - `to_metric(geom: BaseGeometry) -> BaseGeometry` and `to_wgs84(geom) -> BaseGeometry` (EPSG:4326 ↔ EPSG:25831, `always_xy=True`)
  - `fit_court(polygon_m: Polygon) -> CourtFit` where `CourtFit(length_m: float, width_m: float, bearing_deg: float, end_a: Point, end_b: Point)`; `bearing_deg` ∈ [0, 180) is the compass azimuth of the long axis; `end_b` is the end midpoint lying in direction `bearing_deg` from the centroid, `end_a` the one in direction `bearing_deg + 180` (so A is always the southern/western-ish end, B the opposite).
  - `is_plausible_court(fit: CourtFit) -> bool` using the Global Constraints ranges.

- [ ] **Step 1: Write failing tests**

```python
def rect(cx, cy, length, width, bearing):  # metric rectangle helper in the test file
    ...

def test_fit_north_south_court():
    f = fit_court(rect(0, 0, 20, 10, 0))
    assert f.length_m == pytest.approx(20, abs=0.01) and f.width_m == pytest.approx(10, abs=0.01)
    assert f.bearing_deg == pytest.approx(0, abs=0.5)
    assert f.end_a.y < f.end_b.y          # A is south, B is north

def test_fit_rotated_court():
    f = fit_court(rect(0, 0, 20, 10, 52))
    assert f.bearing_deg == pytest.approx(52, abs=0.5)

def test_bearing_wraps_to_0_180():
    assert fit_court(rect(0, 0, 20, 10, 232)).bearing_deg == pytest.approx(52, abs=0.5)

def test_plausibility():
    assert is_plausible_court(fit_court(rect(0, 0, 20, 10, 0)))
    assert not is_plausible_court(fit_court(rect(0, 0, 40, 20, 0)))   # tennis-size

def test_roundtrip_wgs84():
    p = Point(2.17, 41.39)
    assert to_wgs84(to_metric(p)).distance(p) < 1e-7
```

- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement with `shapely.minimum_rotated_rectangle`; bearing = `degrees(atan2(dx, dy)) % 180` of the long side. **Step 4:** Run → PASS.
- [ ] **Step 5:** Commit `Geometry: CRS transforms and court rectangle fit`.

---

### Task 3: OSM extraction

**Files:**
- Create: `pipeline/padelpack/osm.py`, `pipeline/tests/fixtures/mini.osm`
- Test: `pipeline/tests/test_osm.py`

**Interfaces:**
- Consumes: `CityConfig`, `to_metric`.
- Produces: `extract(pbf_or_osm: Path, city: CityConfig) -> RawFeatures` where
  `RawFeatures(boundary: Polygon (WGS84), courts: list[RawFeature], club_areas: list[RawFeature], buildings: list[RawFeature], stops: list[RawFeature], parking: list[RawFeature])` and
  `RawFeature(osm_id: str  # "way/123", "relation/9", "node/5"; geom: BaseGeometry (WGS84); tags: dict[str, str])`.
- Selection rules: courts = `sport` contains `padel` (split on `;`) and (`leisure=pitch` or no leisure); club areas = `leisure in {sports_centre, club, sports_hall}` or `club=sport`; buildings = any `building=*` incl. `building=roof`, plus `building:part` with height; stops = `railway=station|subway_entrance|tram_stop`, `public_transport=platform|stop_position` with `bus=yes`, `highway=bus_stop`; parking = `amenity=parking|bicycle_parking`.
- Everything filtered to features intersecting the boundary relation (Review Focus 3).

- [ ] **Step 1:** Hand-write `mini.osm` (OSM XML) with: a square boundary relation (id 347950 in fixtures via a test `CityConfig`); 2 padel way courts inside a `sports_centre` way; 1 padel node court; 1 padel way court outside the boundary but inside the bbox; 1 `building=roof` covering one court; 3 buildings with `height="15 m"`, `building:levels="4"`, none; one `highway=bus_stop`; one tennis pitch (must be ignored).
- [ ] **Step 2: Write failing tests**

```python
def test_courts_selected_and_clipped(raw):
    ids = {f.osm_id for f in raw.courts}
    assert ids == {"way/101", "way/102", "node/103"}          # way/104 is outside, tennis ignored

def test_node_court_kept_as_point(raw):
    assert next(f for f in raw.courts if f.osm_id == "node/103").geom.geom_type == "Point"

def test_buildings_and_roof(raw):
    assert len(raw.buildings) == 4 and any(b.tags.get("building") == "roof" for b in raw.buildings)

def test_club_area_and_stop(raw):
    assert len(raw.club_areas) == 1 and len(raw.stops) == 1
```

- [ ] **Step 3:** Run → FAIL. **Step 4:** Implement with `osmium.SimpleHandler` + `osmium.geom.WKBFactory` (areas via `apply_file(..., locations=True)` and `area` callback; nodes separately). **Step 5:** Run → PASS.
- [ ] **Step 6:** Commit `OSM extraction with city boundary clipping`.

---

### Task 4: Courts and indoor detection

**Files:**
- Create: `pipeline/padelpack/courts.py`
- Test: `pipeline/tests/test_courts.py`

**Interfaces:**
- Consumes: `RawFeatures`, `fit_court`, `is_plausible_court`.
- Produces: `build_courts(raw: RawFeatures) -> list[Court]` with
  `Court(id: str  # osm_id, polygon: Polygon | None, centroid: Point, bearing_deg: float | None, length_m: float | None, width_m: float | None, plausible: bool, surface: str | None, lit: bool | None, indoor: bool | None, covered: bool | None, access: str | None, fee: bool | None, name: str | None, verified: bool = False)`.
- Indoor rule (Review Focus 5): tags `indoor=yes` or `covered=yes` set the flags directly; otherwise overlap ≥ 50 % of court area with a `building=roof` → `covered=True`; with another building → `indoor=True`; else both `None`.

- [ ] **Step 1: Write failing tests** — from `mini.osm`: `way/101` gets `covered is True`; `way/102` has `indoor is None and covered is None`; `node/103` has `polygon is None and bearing_deg is None`; `lit="yes"` → `True`, `lit="no"` → `False`, missing → `None`; a 40×20 polygon gets `plausible is False` but is still returned.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement (overlap computed in metric CRS). **Step 4:** Run → PASS.
- [ ] **Step 5:** Commit `Courts: orientation, tags, indoor and roof detection`.

---

### Task 5: Clubs

**Files:**
- Create: `pipeline/padelpack/clubs.py`
- Test: `pipeline/tests/test_clubs.py`

**Interfaces:**
- Consumes: `list[Court]`, `RawFeatures.club_areas`.
- Produces: `build_clubs(courts: list[Court], club_areas: list[RawFeature]) -> list[Club]`, `Club(id: str, name: str | None, court_ids: list[str], centroid: Point, address: str | None, phone: str | None, website: str | None, opening_hours: str | None, playtomic_url: str | None, verified: bool = False)`.
- `id` = the area's osm_id when grouped by area, else `"cluster/<first court id>"` (stable across runs because court ids are stable). Address from `addr:street` + `addr:housenumber`; phone from `phone|contact:phone`; website from `website|contact:website`; opening hours from `opening_hours` verbatim. A court's own `name` becomes the club name only when the club has none.

- [ ] **Step 1: Write failing tests** — both courts in the sports centre form one club with that area's id and name; two courts 40 m apart with no area form one `cluster/...` club; two courts 200 m apart form two clubs; every court belongs to exactly one club.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement (single-linkage clustering in metric CRS, threshold 60 m). **Step 4:** Run → PASS.
- [ ] **Step 5:** Commit `Clubs: grouping by area or proximity`.

---

### Task 6: Building heights (OSM + Catastro)

**Files:**
- Create: `pipeline/padelpack/heights.py`
- Test: `pipeline/tests/test_heights.py`

**Interfaces:**
- Consumes: `RawFeatures.buildings`, `parse_metres`, `parse_levels`.
- Produces: `resolve_buildings(buildings: list[RawFeature], catastro: list[CatastroBuilding] | None) -> list[Building]`, `Building(id: str, footprint: Polygon, height_m: float, height_source: Literal["osm_height","osm_levels","catastro_floors","default"], is_roof: bool)`; `load_catastro(path: Path) -> list[CatastroBuilding]`, `CatastroBuilding(footprint: Polygon, floors_above_ground: int)`.
- Order: `height` → `building:levels` (+ `roof:levels` × 0.5) × 3.2 → Catastro floors × 3.2 (matched by ≥ 60 % footprint overlap) → 12.0 default. `building=roof` keeps `height`/`min_height` if present, else 4.0 m, `is_roof=True`.

- [ ] **Step 1: Write failing tests** — `"15 m"` → 15.0 `osm_height`; levels 4 → 12.8 `osm_levels`; no tags + Catastro match with 6 floors → 19.2 `catastro_floors`; no tags, no match → 12.0 `default`; garbage `height="tall"` with levels 2 → 6.4 `osm_levels` (Review Focus 2).
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement. Catastro GML parsing reads `bu-ext2d:numberOfFloorsAboveGround` (or `bu-core2d` equivalent) with `xml.etree.ElementTree` and the GML polygon, EPSG:25831.
- [ ] **Step 4:** Run → PASS.
- [ ] **Step 5: Probe Catastro reachability.** `curl -sL -m 60 <catastro_buildings_atom>`; if it answers, find the Barcelona municipality ZIP and record its URL in `city.json` as `catastro_buildings_zip`. If it does not answer (it timed out from this Mac on 2026-12-10), leave the source absent; `build` must then run with `catastro=None` and log `catastro: unavailable`.
- [ ] **Step 6:** Commit `Building heights from OSM and Catastro`.

---

### Task 7: Trees and transit

**Files:**
- Create: `pipeline/padelpack/trees.py`, `pipeline/padelpack/transit.py`
- Test: `pipeline/tests/test_trees.py`, `pipeline/tests/test_transit.py`, fixture `pipeline/tests/fixtures/trees_sample.csv` (first 20 lines of the real CSV), `pipeline/tests/fixtures/bicing_station_information.json` (3 stations, GBFS v2 shape)

**Interfaces:**
- Produces:
  - `load_trees(csv_path: Path, boundary: Polygon) -> list[Tree]`, `Tree(id: str, point: Point, height_m: float, canopy_radius_m: float, canopy_source: Literal["bcn_category_estimate"])`
  - `load_bicing(json_path: Path) -> list[TransitPoint]`, `transit_points(raw: RawFeatures) -> list[TransitPoint]`, `TransitPoint(id: str, kind: Literal["metro","rail","tram","bus","bicing","parking","bike_parking"], name: str | None, point: Point, lines: str | None)`
- Tree estimate table keyed on `categoria_arbrat` (CSV column), palms detected by `tipus_element` containing `PALMERA`:

| category | height_m | canopy_radius_m |
|---|---|---|
| EXEMPLAR | 20 | 6 |
| PRIMERA | 18 | 5 |
| SEGONA | 12 | 3.5 |
| TERCERA | 7 | 2.5 |
| palm (any) | 12 | 2 |
| unknown | 8 | 2.5 |

- [ ] **Step 1: Write failing tests** — sample row `0000423AR` (Pinus pinea, EXEMPLAR) → 20 / 6; row `0000692AR` (PALMERA VIARI, TERCERA) → 12 / 2; rows with empty lat/lon are skipped; Bicing fixture gives 3 `bicing` points with names; `mini.osm` bus stop becomes kind `bus`.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement (CSV via `csv.DictReader`, utf-8; lat/lon columns `latitud`/`longitud`). **Step 4:** Run → PASS.
- [ ] **Step 5:** Commit `Trees with canopy estimates, transit and Bicing`.

---

### Task 8: Overrides and review report

**Files:**
- Create: `pipeline/padelpack/overrides.py`, `pipeline/padelpack/report.py`
- Test: `pipeline/tests/test_overrides.py`

**Interfaces:**
- Consumes: `Court`, `Club`.
- Produces: `apply_overrides(courts, clubs, overrides: dict) -> tuple[list[Court], list[Club], list[str]]` (third item: warnings); `write_report(courts, clubs, warnings, path: Path) -> None`.
- Overrides format:

```json
{
  "courts": { "way/123": { "indoor": false, "covered": false, "bearing_deg": 52, "verified": true } },
  "clubs":  { "way/900": { "name": "…", "website": "…", "phone": "…", "opening_hours": "Mo-Su 08:00-23:00",
                           "playtomic_url": "…", "note": { "en": "…", "es": "…", "ca": "…", "uk": "…" }, "verified": true } },
  "hide": ["way/555"],
  "merge_clubs": [["cluster/way/1", "way/900"]]
}
```

- [ ] **Step 1: Write failing tests** — a court override sets `indoor` and `verified`; `hide` removes a court and drops a club left empty; `merge_clubs` moves courts into the second club and removes the first; an override for `way/999999` (absent) yields a warning `stale override: way/999999` and no exception (Review Focus 4); a `note` without `en` raises `ValueError` naming the club.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement. Report is markdown: counts (courts, plausible, indoor/covered/unknown, verified), then a table of unverified clubs with OSM link `https://www.openstreetmap.org/<osm_id>`, ICGC viewer link `https://www.instamaps.cat/#/<zoom 19 lat lon>` (format checked by opening one), and the club's website if known; then warnings.
- [ ] **Step 4:** Run → PASS.
- [ ] **Step 5:** Commit `Overrides and review report`.

---

### Task 9: Pack writer, basemap tiles, CLI

**Files:**
- Create: `pipeline/padelpack/pack.py`, `pipeline/padelpack/tiles.py`, `pipeline/padelpack/cli.py`, `pipeline/tilemaker/config.json`, `pipeline/tilemaker/process.lua`
- Test: `pipeline/tests/test_pack.py`, `pipeline/tests/test_cli.py`

**Interfaces:**
- Consumes: everything above.
- Produces (the contract plan 2 reads):
  - `build/<city>/pack.sqlite` with tables
    - `courts(id TEXT PK, club_id TEXT, polygon_geojson TEXT NULL, lon REAL, lat REAL, bearing_deg REAL NULL, length_m REAL NULL, width_m REAL NULL, plausible INT, surface TEXT, lit INT NULL, indoor INT NULL, covered INT NULL, access TEXT, fee INT NULL, verified INT)`
    - `clubs(id TEXT PK, name TEXT, lon REAL, lat REAL, address TEXT, phone TEXT, website TEXT, opening_hours TEXT, playtomic_url TEXT, note_json TEXT, verified INT)`
    - `buildings(rowid INTEGER PK, id TEXT, footprint_wkb BLOB, height_m REAL, height_source TEXT, is_roof INT)` + `buildings_rtree(rowid, min_lon, max_lon, min_lat, max_lat)` (R*Tree virtual table)
    - `trees(rowid INTEGER PK, id TEXT, lon REAL, lat REAL, height_m REAL, canopy_radius_m REAL)` + `trees_rtree`
    - `transit(id TEXT PK, kind TEXT, name TEXT, lon REAL, lat REAL, lines TEXT)`
    - `meta(key TEXT PK, value TEXT)`
  - `build/<city>/basemap.pmtiles` (zoom 10–16; layers `water`, `landuse`, `park`, `building`, `road`, `place`, `pitch`)
  - `build/<city>/manifest.json`: `{ "city": "barcelona", "name": "Barcelona", "version": "<YYYYMMDD>.<n>", "bbox": [...], "center": [lon, lat], "timezone": "Europe/Madrid", "counts": {...}, "sources": [{"name": "OpenStreetMap", "licence": "ODbL", "date": "..."}, ...] }`
  - CLI: `padelpack fetch <city>` (downloads extract, trees CSV, Bicing JSON into `data/<city>/`), `padelpack build <city>` (fetch if missing, then everything, then report), `padelpack report <city>`.

- [ ] **Step 1: Write failing tests** — `write_pack` on the `mini.osm` pipeline output: `SELECT count(*) FROM courts` = 3; node court row has `polygon_geojson IS NULL`; an R*Tree query for a bbox around `way/101` returns the roof building; `manifest.json` has `timezone == "Europe/Madrid"` and a `sources` entry with `"licence": "ODbL"`; `padelpack build` with a fixture city config pointing at `mini.osm` exits 0 and creates all three files (tilemaker step skipped via `--no-tiles` in the test).
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement pack writer and CLI (argparse). **Step 4:** Implement `tiles.py` calling `tilemaker --input <pbf clipped by bbox via osmium-tool or tilemaker --bbox> --output basemap.pmtiles --config ... --process ...`; layer config written by hand, kept minimal to the seven layers above. **Step 5:** Run tests → PASS.
- [ ] **Step 6:** Commit `Pack writer, basemap tiles and CLI`.

---

### Task 10: Build Barcelona and verify clubs

**Files:**
- Modify: `cities/barcelona/overrides.json`
- Create: `docs/data/barcelona-report.md` (generated, committed for review)

- [ ] **Step 1:** `cd pipeline && uv run padelpack build barcelona`. Expected: exit 0; report shows ~156 courts (± recent OSM edits), basemap.pmtiles under 60 MB, pack.sqlite under 40 MB. If sizes exceed that, simplify building footprints (0.5 m tolerance) and raise basemap minzoom, then rebuild.
- [ ] **Step 2:** Sanity checks by query: share of courts with `bearing_deg` ≥ 90 %; share of buildings with `height_source='default'` reported; three random courts opened on OSM and their bearing compared with the imagery (within 5°).
- [ ] **Step 3: Verify clubs.** For every club in the report: confirm name, outdoor/indoor/covered via ICGC orthophoto, website, phone, hours from the club's own site; Playtomic URL only if the club's own site links to it. Write results to `overrides.json` with `verified: true`. Unclear ones stay unverified.
- [ ] **Step 4:** Rebuild; report shows every named club verified and no stale overrides.
- [ ] **Step 5:** Commit `Barcelona pack: verified clubs and review report`.
