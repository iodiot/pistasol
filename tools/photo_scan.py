"""Review sheets of the PNOA aerial photo over a city's sports places, to find the padel courts the map lacks.

    cd pipeline && uv run --with pillow python ../tools/photo_scan.py <city> [--tiles N] [--only i,j]

1. The search area: sports places, pitches of any sport, schools and universities from OSM, 40 m around them.
2. The photo over it, in tiles of 1024 px at 0.3 m (cached under data/<city>/photo.../, tile i,j covering EPSG:25831
   x from i*307.2 m and y from j*307.2 m).
3. Sheets of nine tiles at half resolution with the pack's courts outlined in red and each tile labelled i,j
   (build/<city>/photo-review/). Courts on them without a red outline are the ones the map lacks; place them with
   tools/court_photo.py and add them to the city's overrides (add_courts).
Colour and shape detection was tried and missed most courts (many stand under pale translucent roofs), so the
finding is done by eye. Photo: the one named in city.json, else PNOA, © Instituto Geográfico Nacional (CC BY 4.0).
"""
from __future__ import annotations

import argparse
import io
import json
import sqlite3
import sys
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import osmium
import shapely
from PIL import Image, ImageDraw, ImageFont
from shapely import wkb
from shapely.geometry import box, shape
from shapely.ops import unary_union

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "pipeline"))
from aerial import photo_url  # noqa: E402
from padelpack.geo import to_metric  # noqa: E402

PX = 1024
M_PER_PX = 0.3
TILE_M = PX * M_PER_PX
SEARCH_BUFFER_M = 40
MIN_M2 = 1500   # a tile with less of the search area than this is not worth a look


def search_area(city: str, bbox) -> shapely.Geometry:
    """Sports places inside the city's area (its boundary and area_buffer_m around it, as the build keeps)."""
    from padelpack.city import load_city
    from padelpack.osm import extract
    area = to_metric(extract(ROOT / "data" / city / "city.osm.pbf", load_city(city, ROOT)).area)
    fab = osmium.geom.WKBFactory()
    geoms = []

    class H(osmium.SimpleHandler):
        def area(self, a):
            t = {k.k: k.v for k in a.tags}
            if (t.get("leisure") in ("sports_centre", "pitch", "track", "stadium", "club", "sports_hall", "fitness_centre")
                    or t.get("amenity") in ("school", "college", "university") or t.get("club") == "sport"
                    or "sport" in t):
                try:
                    geoms.append(to_metric(wkb.loads(fab.create_multipolygon(a), hex=True)))
                except Exception:
                    pass

    H().apply_file(str(ROOT / "data" / city / "city.osm.pbf"), locations=True)
    return unary_union([g.buffer(SEARCH_BUFFER_M) for g in geoms]).intersection(area)


def photo_dir(city: str) -> Path:
    """The cache of the photo's tiles, one for each source."""
    layer = json.loads((ROOT / "cities" / city / "city.json").read_text()).get("photo", {}).get("layer")
    return ROOT / "data" / city / (f"photo-{layer}" if layer else "photo")


def fetch(city: str, cfg: dict, i: int, j: int) -> Path | None:
    path = photo_dir(city) / f"{i}_{j}.jpg"
    if path.exists():
        return path
    path.parent.mkdir(parents=True, exist_ok=True)
    url = photo_url(cfg, i * TILE_M, j * TILE_M, (i + 1) * TILE_M, (j + 1) * TILE_M, PX, PX)
    for attempt in range(4):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "padelpack-photo-scan"})
            with urllib.request.urlopen(req, timeout=60) as resp:
                data = resp.read()
            Image.open(io.BytesIO(data)).verify()
            path.write_bytes(data)
            return path
        except Exception:
            time.sleep(2 * (attempt + 1))
    print(f"tile {i},{j} failed: left out", flush=True)
    return None


def sheets(city: str, tiles: list[tuple[int, int]], out_dir: Path) -> list[dict]:
    """Review sheets: nine tiles at half resolution (0.6 m a pixel) in three rows, in the tiles' order and so mostly
    neighbours from south to north, the pack's courts outlined in red, each tile labelled with its i,j. Unmapped
    courts are found by eye on these."""
    db = sqlite3.connect(ROOT / "build" / city / "pack.sqlite")
    known = [to_metric(shape(json.loads(g))) for (g,) in db.execute(
        "SELECT polygon_geojson FROM courts WHERE polygon_geojson IS NOT NULL")]
    tree = shapely.STRtree(known)
    font = ImageFont.load_default(size=20)
    out_dir.mkdir(parents=True, exist_ok=True)
    for old in out_dir.glob("sheet-*.jpg"):
        old.unlink()
    have = sorted(t for t in tiles if (photo_dir(city) / f"{t[0]}_{t[1]}.jpg").exists())
    index = []
    half = PX // 2
    for n in range(0, len(have), 9):
        cells = have[n:n + 9]
        sheet = Image.new("RGB", (3 * half, 3 * half), (40, 40, 40))
        d = ImageDraw.Draw(sheet)
        for k, (i, j) in enumerate(cells):
            ox, oy = k % 3 * half, k // 3 * half
            sheet.paste(Image.open(photo_dir(city) / f"{i}_{j}.jpg").resize((half, half)), (ox, oy))
            x0, y1 = i * TILE_M, (j + 1) * TILE_M
            frame = box(x0, y1 - TILE_M, x0 + TILE_M, y1)
            for at in tree.query(frame):
                inside = known[at].exterior.intersection(frame)
                for line in getattr(inside, "geoms", [inside]):
                    if line.geom_type == "LineString":
                        d.line([(ox + (x - x0) / (2 * M_PER_PX), oy + (y1 - y) / (2 * M_PER_PX)) for x, y in line.coords],
                               fill=(255, 0, 0), width=2)
            d.rectangle([ox, oy, ox + half - 1, oy + half - 1], outline=(255, 255, 0))
            d.text((ox + 4, oy + 2), f"{i},{j}", fill=(255, 255, 0), font=font, stroke_width=2, stroke_fill=(0, 0, 0))
        name = f"sheet-{n // 9:04d}.jpg"
        sheet.save(out_dir / name, quality=85)
        index.append({"sheet": name, "tiles": [list(c) for c in cells]})
    (out_dir / "index.json").write_text(json.dumps(index))
    return index


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("city")
    ap.add_argument("--tiles", type=int, default=0, help="only the first N tiles (to try settings)")
    ap.add_argument("--only", action="append", default=[], help="a tile i,j")
    ap.add_argument("--workers", type=int, default=4)
    args = ap.parse_args()

    cfg = json.loads((ROOT / "cities" / args.city / "city.json").read_text())
    if args.only:
        tiles = [tuple(int(v) for v in t.split(",")) for t in args.only]
    else:
        area = search_area(args.city, cfg["bbox"])
        x0, y0, x1, y1 = area.bounds
        tiles = [(i, j) for i in range(int(x0 // TILE_M), int(x1 // TILE_M) + 1)
                 for j in range(int(y0 // TILE_M), int(y1 // TILE_M) + 1)
                 if box(i * TILE_M, j * TILE_M, (i + 1) * TILE_M, (j + 1) * TILE_M).intersection(area).area > MIN_M2]
        if args.tiles:
            tiles = tiles[: args.tiles]
    print(f"{len(tiles)} tiles", flush=True)
    with ThreadPoolExecutor(args.workers) as ex:
        list(ex.map(lambda t: fetch(args.city, cfg, *t), tiles))
    index = sheets(args.city, tiles, ROOT / "build" / args.city / "photo-review")
    print(f"{len(index)} review sheets -> build/{args.city}/photo-review/")


if __name__ == "__main__":
    main()
