# How a city pack is made, and how to add a city

Pista Sol works offline from a **city pack**: everything the app needs about a city, built once on a Mac by the
`padelpack` pipeline and copied into the app. This page walks through the pipeline as it stands, what it gives for
Barcelona, and the steps to add another city.

## What a pack is

`build/<city>/` holds four files:

| File | What is in it |
| --- | --- |
| `pack.sqlite` | Courts, clubs, buildings with heights, trees, transit and parking points, amenities around clubs, with R*Tree indexes so the app finds what is near a court fast. |
| `basemap.pmtiles` | The vector basemap the app draws (zoom 10–16): land use, water, roads, buildings, place names. |
| `manifest.json` | City id and name, version, bbox, centre, time zone, counts, and the data sources with their licences (shown in the app under Data sources). |
| `report.md` | A review list for people, not the app: counts, every club not yet checked by hand with links to OSM and aerial imagery, and warnings (stale overrides). |

The app downloads the pack from the GitHub release (see "How the app gets a city") and reads it with
`PistaSolKit/Pack/CityPack.swift`.
Sun positions, shadows, sun in the eyes and the best time to play are worked out on the phone from the pack.

## The pipeline, step by step

`uv run padelpack build <city>` runs these steps in order (`pipeline/padelpack/cli.py`). All measuring happens in
metres (EPSG:25831); everything is stored as WGS84 longitude/latitude.

1. **Fetch** (`fetch`): the regional OpenStreetMap extract from Geofabrik, the city's tree inventory and, in Spain,
   the Catastro building parts for the province (downloaded once into `data/<city>/`; later builds reuse them).
   Catastro is served over TLS signed by the FNMT root, which is bundled and pinned in `padelpack/certs/`.
2. **Clip** (`clip`): `osmium extract` cuts the extract to the basemap bbox (the city bbox plus a margin).
3. **Read OSM** (`osm.py`): one pass collects padel courts (`sport=padel`), club areas
   (`leisure=sports_centre|club|sports_hall`, `club=sport`), named padel places, named sports places, schools and
   parks, buildings, transit stops, parking and amenities. The city is the boundary relation buffered by
   `area_buffer_m` (Barcelona: 7 km, so L'Hospitalet, Cornellà, Sant Cugat… count too).
4. **Courts** (`courts.py`): each court polygon is fitted with its minimum rotated rectangle, which gives the length,
   width and orientation (bearing of the long side). A shape of 16–25 × 8–13 m is a real court. A court under a
   building or `building=roof` (≥ 50 % overlap) is marked indoor or covered. A named padel place with no mapped court
   within 150 m becomes one unmapped court, so the club can still be found.
   An outline that holds a grid of courts (a row side by side, or rows of them) is cut into those courts
   (`split_blocks`, ids `<osm id>#1`, `#2`, ...) when its size divides into cells of 18–24 × 9–13.5 m and it is
   close to a rectangle. Barcelona: 75 courts come from such blocks.
5. **Orientation for the rest** (`infer_orientations`): a mapped shape that is not a single court still tells the
   orientation. A block about 20 m deep holds courts side by side across it, a narrow or half-mapped court follows its
   long side. A square outline, or a court mapped as a point, takes the orientation of the nearest known court within
   200 m (courts of one club are almost always parallel). Such courts are treated as standard 20 × 10 m courts at
   their mapped centre. Barcelona: 282 of 305 courts have an orientation.
6. **Clubs** (`clubs.py`): courts inside a club area form that club. The rest are clustered (courts within 60 m).
   Names come from, in order: the club area's `name`, a court's `name` (not one that is only a court number), the nearest named padel place within 150 m,
   and the named sports place or school the courts stand in (within 40 m). Other names people use become **aliases**
   for search: `alt_name`, `short_name`, `official_name`, `old_name`, `brand`, `name:ca|es|en`, and the park the
   courts are in. The app's search matches every word of a query against the start of a word or the initials of
   words in a row, so "CN Montjuïc" finds Club Natació Montjuïc and "CEM Maresme" the Complex Esportiu Municipal.
7. **Overrides** (`overrides.py`): hand-checked corrections from `cities/<city>/overrides.json` win over the data
   (see below). An override naming an id that is no longer in OSM is reported as stale, the build goes on.
   Then **residents' courts** (`private.py`): the one or two unnamed courts that stand inside `landuse=residential`
   are marked `access=private` where OSM does not say. They stay on the map, for the people who live there; the app's
   "Public only" filter leaves them out.
   Then **court numbers** (`court_numbers.py`): a court's number comes from its `ref`, `local_ref` or
   `court:number`, or a `name` like "Pista 3", or an override. The other courts of a club are numbered the way a club
   counts: rows of courts side by side, one row after another. Of the eight ways to run that count, the one that puts
   the most mapped numbers in their place wins (then a count from 1); a club with none is counted west to east, or
   north to south. These numbers are marked estimated, and a club's only court gets none. Barcelona: 274 of 305
   courts numbered, 8 from the map. A number a club uses can be set by hand with the court field `number`.
8. **Shade area** (`shade.py`): only the ground within 300 m of a court matters, so buildings and trees are kept only
   there (Barcelona: 26 251 of 338 949 buildings). This keeps the pack small (11 MB, 4.5 MB compressed).
9. **Building heights** (`heights.py`): OSM `height` → OSM `building:levels` × 3.2 m → Catastro building parts →
   12 m default (4 m for a roof). An OSM outline with no height is replaced by the Catastro parts inside it, merged
   by floor count: a block mapped as one outline often hides a low courtyard between tall wings, and that courtyard
   is where many courts are. Barcelona: 442 buildings are left at the default height.
10. **Trees** (`trees.py`): the city's street-tree inventory, with height and canopy estimated from the tree category
    (Barcelona's `categoria_arbrat`; palms get a narrow crown).
11. **Transit and amenities** (`transit.py`, `amenities.py`): metro, train, tram, bus stops, bike-share and parking
    points near courts, and what is within 150 m of each club (cafés, water, toilets, gyms…).
12. **Write** (`pack.py`), **tiles** (`basemap.py`, `tiles.py`, with tippecanoe), **report** (`report.py`).

## Overrides: the hand-checked layer

`cities/<city>/overrides.json`:

```json
{
  "courts": { "way/123": { "indoor": true, "bearing_deg": 45, "verified": true } },
  "clubs": {
    "way/1066729727": {
      "aliases": ["Let's Pàdel"],
      "website": "https://…", "phone": "+34 …", "opening_hours": "Mo-Fr 08:00-23:00",
      "showers": true, "cafe_on_site": true,
      "note": { "en": "Rooftop courts", "es": "…", "ca": "…", "uk": "…" }
    }
  },
  "merge_clubs": [["cluster/way/1", "way/200"]],
  "hide": ["node/999"]
}
```

- `hide_buildings`: ids of buildings the map draws where there is none (a roof drawn over an open-air court).
- Court fields: `indoor`, `covered`, `lit`, `bearing_deg`, `surface`, `access`, `fee`, `name`, `number`, `verified`.
- `add_courts`: a court the map lacks, seen on the aerial photo, as `{"manual/<club id>-<n>": {"club": ..., "lon":
  ..., "lat": ..., "bearing_deg": ...}}` plus any court field. It is a standard 20 × 10 m court at that centre.
- `tools/court_photo.py <city> <club id> ...` draws a pack's courts over the PNOA aerial photo with a 10 m grid
  (`--margin` for more around them). `--add x,y,bearing` draws a court at a point read off the grid and prints its
  `lon`/`lat` for `add_courts`; `--split <court id>:3x1` shows how a mapped block divides. Club websites give how
  many courts a club has; the photo shows where they are.
- Club fields: `name`, `aliases` (added to the ones from OSM), `website`, `phone`, `address`, `opening_hours`,
  `playtomic_url`, `note` (English required), `verified`, and what is on site: `showers`, `lockers`,
  `changing_rooms`, `racket_rental`, `cafe_on_site`, `parking_on_site`.
- An unknown field stops the build, so a typo never passes silently.

Where possible, fix the data in OpenStreetMap itself (name, `alt_name`, `indoor`, a court drawn as a point) and leave
overrides for what OSM cannot hold. **Sources:** OpenStreetMap, the Catastro, the city's open data, aerial imagery for
checks, and clubs' own websites. Never copy content from Google Maps or Playtomic. A name the person maintaining
the city knows first-hand (they play there) is fine.

## Adding a city

1. **Tools**: `brew install uv osmium-tool tippecanoe`.
2. **Config**: create `cities/<id>/city.json`. Barcelona's, as a model:

   ```json
   {
     "id": "barcelona",
     "name": "Barcelona",
     "osm_extract_url": "https://download.geofabrik.de/europe/spain/cataluna-latest.osm.pbf",
     "boundary_relation_id": 347950,
     "bbox": [1.989, 41.269, 2.292, 41.516],
     "timezone": "Europe/Madrid",
     "area_buffer_m": 5000,
     "basemap_margin_deg": 0.05,
     "sources": {
       "trees_csv": "https://opendata-ajuntament.barcelona.cat/…/download",
       "catastro_buildings_atom": "https://www.catastro.hacienda.gob.es/INSPIRE/buildings/08/ES.SDGC.BU.atom_08.xml"
     }
   }
   ```

   - `osm_extract_url`: the smallest Geofabrik region that holds the city.
   - `boundary_relation_id`: the city's administrative boundary relation in OSM (search the city on
     openstreetmap.org, open the boundary, take the relation number).
   - `bbox`: min lon, min lat, max lon, max lat around the boundary plus `area_buffer_m`.
   - `catastro_buildings_atom` (Spain only): the province's atom feed, `…/buildings/<province code>/ES.SDGC.BU.atom_<code>.xml`
     where the code is the province's INE number (Barcelona is 08). Outside Spain leave it out: heights then come from OSM
     and the default, so check how many buildings fall back to the default in `manifest.json`.
   - `trees_csv`: only if the city publishes a tree inventory. The reader in `trees.py` knows Barcelona's columns
     (`codi`, `longitud`, `latitud`, `categoria_arbrat`, `tipus_element`); another city needs its own small reader,
     or no trees (shadows then come from buildings only). Porto's inventory (`trees_csv_aged`: its coordinate system)
     records each tree's kind and age, and the size is estimated from them.
   - `center`: where the map opens, when the middle of its courts is no place to start (Barcelona's lies in the hills).
   - `bbox` must hold the whole area (the boundary with `area_buffer_m` around it): the build stops when it does not.
   - `country`: the ISO code ("ES", "PT"); the app lists the cities by country, under its flag.
   - `photo`: the aerial photo the review tools use (`wms`, `layer`, and `crs` when the service does not know
     EPSG:25831), else Spain's PNOA. Porto's is the DGT's 25 cm one of 2025.
3. **Overrides**: start with `{"courts": {}, "clubs": {}, "merge_clubs": [], "hide": []}` in
   `cities/<id>/overrides.json`.
4. **Build**: `cd pipeline && uv run padelpack build <id>`. The first run downloads the extract and the Catastro
   files (Barcelona: about 2.6 GB of building parts); later runs take a few minutes.
5. **Review** `build/<id>/report.md`, club by club, with the OSM and imagery links:
   - unnamed clubs (`—`): find the name (club website, municipal sports pages) and add it to OSM or as an override;
   - courts marked indoor/covered/unknown that you know otherwise;
   - courts with no orientation: draw them in OSM as areas if you can see them on imagery;
   - stale overrides at the end.
   Rebuild until the report reads right.
6. **What the map lacks** (a few hours with agents; Barcelona went from 368 courts to 573 this way):
   - **Club facts.** Split the clubs into batches of about 12 and give each batch to an agent with
     `tools/prompts/club-facts.md`: hours, phone, website and what is on site, from each club's own website (the
     club's Playtomic page only where it has no site). Merge into `overrides.json`, filling only empty fields and
     leaving out anything from a directory, an aggregator or a search snippet. The court counts the sites give show
     which clubs miss courts on the map.
   - **Courts on the aerial photo.** `cd pipeline && uv run --with pillow python ../tools/photo_scan.py <id>`
     downloads the PNOA photo over every sports place, pitch and school in the city's area (the boundary and
     `area_buffer_m`, as the build keeps; Barcelona: about 2000 tiles, half an hour) and makes review sheets with the known courts outlined in red. Give the sheets to about eight
     agents with `tools/prompts/photo-review.md`; they place each missing court with `tools/court_photo.py` and
     list outlines that are not padel. Look at every find yourself on `court_photo.py` before it goes into
     `add_courts` (ids `photo/<lon>,<lat>`; a court with no `club` joins the clubs like a mapped one) or `hide`.
     Colour and shape detection on the photo was tried and missed most courts (many stand under pale translucent
     roofs); finding them by eye works.
   - **Numbers.** Only clubs' own court plans, and people who play there, give real numbers: set them with the
     court field `number`. The rest are counted to agree with them.
7. **Tests**: `uv run pytest` in `pipeline/`. If the pack format changed, rebuild the app's test pack with
   `sh tests/make_app_fixture.sh` and run `swift test` in `app/PistaSolKit/`. Then check that every club can be
   found the ways people type it (full name, single words, initials such as "CN Montjuïc", every alias):
   `PS_REAL_PACK=$PWD/../../build/<id> swift test --filter everyClubIsFound` in `app/PistaSolKit/`.
8. **Publish**: `tools/publish-packs.sh` writes `build/cities.json` (`padelpack index`: every built city with the
   size and SHA-256 of each file) and uploads it with the packs to the GitHub release `city-packs`. A file that changed
   goes up under a new name (`barcelona-pack-<start of its SHA-256>.sqlite`): GitHub serves a replaced file's old
   contents for some minutes, and a list and files that do not match fail their check on the phone. The files of the
   list before are kept, older ones deleted; `DRY=1 tools/publish-packs.sh` says what it would do. The app reads the
   list at launch, so a new city needs no new app version.

## How the app gets a city

- No city ships inside the app; only the list (`build/cities.json`) is copied in at build time
  (`app/scripts/copy-city-index.sh`), so the first launch can show the cities while it fetches the newest list.
- The first launch asks for a city and downloads it. Other cities download from the city menu, or when the person
  is in one: a downloaded city comes up by itself, and one not downloaded yet is offered ("You're in València —
  download the courts and the map?"). Each file is checked against its SHA-256 from the list before the pack is used.
- At launch, and when the app comes back after six hours or more, the list is fetched again and every city on the
  phone with a newer pack updates itself; only the files that changed are downloaded (the map tiles rarely do), and
  the city on screen switches to the new data at the same day and hour. Publishing packs is all a data change needs.
- The list says which pack format each city has (`pack_format`); an app too old for a pack does not list it.
- To try a pack before publishing it, serve it from the Mac and point the app at that list:

  ```sh
  cd pipeline && uv run padelpack index --base-url http://localhost:8899
  mkdir -p /tmp/packs && python3 -c "
import json, os
for c in json.load(open('../build/cities.json'))['cities']:
    for f in c['files']:
        link = '/tmp/packs/' + f['url'].rsplit('/', 1)[-1]
        os.path.lexists(link) or os.symlink(os.path.abspath(f\"../build/{c['id']}/{f['name']}\"), link)"
  cp ../build/cities.json /tmp/packs/ && python3 -m http.server 8899 -d /tmp/packs
  ```

  and launch the app in the simulator with `-PSCityIndexURL http://localhost:8899/cities.json`.

## Barcelona, where it stands

- 305 courts (282 with an orientation), 74 clubs (44 named in OSM), 26 251 buildings with heights from OSM and
  the Catastro (442 at the default), 18 347 trees, 17 188 transit points.
- Pack 11 MB (4.5 MB compressed), basemap 42 MB.
- Still to do by hand: names for the unnamed clubs (the report lists them), indoor/covered checks, and the 23 courts
  with no orientation: 13 mapped only as points, 2 lone squares, and the 8 square outlines at Complex Esportiu
  Municipal Olimpia.
