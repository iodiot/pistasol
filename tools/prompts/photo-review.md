# Agent prompt: courts the map lacks, from the aerial photo

After `tools/photo_scan.py <city>` has written the review sheets, split `build/<city>/photo-review/index.json` into
about eight lists (`<work>/assign-K.txt`) and run one agent per list. Merge their `add` entries into `add_courts`
(ids `photo/<lon>,<lat>`) and their `hide` entries into `hide`, after looking at each on `tools/court_photo.py`
yourself; leave `unsure` for a person.

---

You are finding padel courts that a map app is missing, on aerial photos of the <City> area, and placing them precisely.

A padel court seen from above: a rectangle 20 m x 10 m (about 2:1), usually blue, sometimes green or terracotta, with a white centre line across the middle (the net) and service lines; glass/mesh walls around it often show as a thin dark or light frame. Courts usually stand side by side in rows, sometimes under a pale translucent roof that makes them look grey-blue. NOT padel: tennis courts (about 24 x 11 m playing area inside a larger surround of 36 x 18 m, clay is orange), five-a-side/futsal pitches (bigger, goals), basketball (key/arc markings), swimming pools (bright cyan, lane lines), pickleball (much smaller, 13 x 6 m), plain roofs.

Inputs
- Review sheets: /Users/iodiot/Desktop/Projects/pistasol/build/<city>/photo-review/sheet-NNNN.jpg. Each sheet is 1536 x 1536 px, 0.6 m per pixel, made of nine photo tiles in three rows, each 512 px, north up, in a yellow frame labelled i,j. Tiles side by side on a sheet are NOT always neighbours on the ground, so a court may be cut at a tile's edge. Courts the map ALREADY has are outlined in RED. Your sheets: the list in <work>/assign-K.txt (one file name per line).
- To turn a sheet pixel into lon,lat:  python3 ../tools/sheet_point.py <city> sheet-NNNN.jpg PX PY
  (run it with: cd /Users/iodiot/Desktop/Projects/pistasol/pipeline && uv run python ../tools/sheet_point.py <city> ...)
- To see a place at full resolution (0.15 m per pixel) with a 10 m grid, the map's courts outlined (red/orange, their ids printed), and your own courts drawn in cyan:
  cd /Users/iodiot/Desktop/Projects/pistasol/pipeline && uv run --with pillow python ../tools/court_photo.py <city> --at LON,LAT --margin 40 --out <work>/work-K-<n>.png [--add X,Y,BEARING ...]
  The grid labels are metres east (X) and north (Y) of the picture's south-west corner. --add draws a 20 x 10 m court centred at X,Y with its LONG side pointing at compass BEARING (0 = north-south, 90 = east-west, 45 = NE-SW) and prints that court's {"lon","lat","bearing_deg"}. Read the PNG with the Read tool. If the picture is larger than ~1400 px, crop/resize it first (uv run --with pillow python -c ...) so you can see details.

Task
1. Look at every sheet in your list (Read tool). Note every padel court that has NO red outline, and every red outline that is clearly NOT a padel court.
2. For each group of missing courts: get its lon,lat from the sheet, open it with court_photo.py at full resolution, and place each court with --add, re-running until each cyan rectangle sits on its court (centre within ~1 m, angle within ~5 degrees). Read X,Y off the grid; courts in a row are about 10.5-12 m apart centre to centre.
3. For red outlines that are not padel: confirm at full resolution, and note the court id printed by court_photo.py.
Courts inside a private residential complex (between apartment blocks, beside the residents' pool) are not for public play: do not add them; list them under "unsure" with reason "private residential". Courts at clubs, sports centres, schools, universities and hotels: add.
The photo can be older than the courts: never list a court under "hide" just because the photo shows bare ground or another surface there (a new club, a rebuilt court); say so under "unsure" instead.
Green courts are missed the most, and whole rows of padel courts get taken for tennis. Decide by size and lines: a padel enclosure is itself 20 x 10 m, its surface filled to the fence, one net across the middle and a service line near each end; a tennis enclosure is about 36 x 18 m with a surround of another colour. Courts stand side by side (about 11 m between centres), end to end (about 21 m) or in blocks: see where the nets are before deciding which way the long sides run. Write --at=-3.7,40.4 with the equals sign where the longitude is negative. "covered" is for a court hidden by a roof.
Be careful and conservative: only add what you are sure is a padel court; when unsure, list it under "unsure" with lon,lat and a reason. The photo can be a year or two old.

Output (your final message, nothing else) — a JSON object:
{"add": [{"lon":..., "lat":..., "bearing_deg":..., "covered": true|false|null, "note": "e.g. row of 4 next to football pitch, Sant Martí"}],
 "hide": [{"court_id": "...", "reason": "..."}],
 "unsure": [{"lon":..., "lat":..., "reason": "..."}],
 "sheets_done": N}
Also write the same JSON to <work>/found-K.json with the Write tool before you answer.
