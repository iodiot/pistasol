"""padelpack fetch|build|report <city>"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import logging
import shutil
import subprocess
import sys
from pathlib import Path

import requests
import shapely
from shapely.geometry import box

from .amenities import build_amenities
from .basemap import export_layers
from .catastro import PARTS_SUFFIX, fetch_catastro
from .city import CityConfig, city_dir, load_city
from .clubs import build_clubs
from .court_numbers import number_courts
from .courts import build_courts, infer_orientations, split_blocks
from .fixes import apply_fix, describe, parse_fix
from .heights import load_catastro, resolve_buildings
from .index import RELEASE_URL, write_index
from .osm import extract
from .overrides import apply_overrides, loose_added_courts
from .pack import write_pack
from .private import mark_private
from .report import write_report
from .shade import court_shade_area
from .tiles import build_tiles
from .transit import transit_points
from .trees import load_trees, load_trees_aged_csv, load_trees_geojson, load_trees_projected_csv

log = logging.getLogger("padelpack")
DEFAULT_ROOT = Path(__file__).resolve().parents[2]
BBOX_SLACK_DEG = 0.001


def _download(url: str, dest: Path) -> Path:
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".part")
    with requests.get(url, stream=True, timeout=120, headers={"User-Agent": "padelpack/0.1"}) as r:
        r.raise_for_status()
        with open(tmp, "wb") as fh:
            for chunk in r.iter_content(1 << 20):
                fh.write(chunk)
    tmp.rename(dest)
    return dest


def _fetch_arcgis_points(layer_url: str, dest: Path, fields: str = "objectid,altura,copa", page: int = 2000) -> Path:
    """Every point of an ArcGIS map-service layer, one GeoJSON feature per line (the service hands out pages)."""
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".part")
    offset = 0
    with open(tmp, "w", encoding="utf-8") as out:
        while True:
            r = requests.get(f"{layer_url}/query", timeout=120, headers={"User-Agent": "padelpack/0.1"}, params={
                "where": "1=1", "outFields": fields, "orderByFields": "objectid", "f": "geojson",
                "resultOffset": offset, "resultRecordCount": page})
            r.raise_for_status()
            features = r.json().get("features", [])
            for f in features:
                out.write(json.dumps(f, ensure_ascii=False) + "\n")
            if len(features) < page:
                break
            offset += page
    tmp.rename(dest)
    return dest


def fetch(city: CityConfig, data: Path) -> None:
    extract_path = data / "extract.osm.pbf"
    if not extract_path.exists():
        log.info("downloading %s", city.osm_extract_url)
        _download(city.osm_extract_url, extract_path)
    trees_url = city.sources.get("trees_csv")
    if trees_url and not (data / "trees.csv").exists():
        log.info("downloading trees")
        _download(trees_url, data / "trees.csv")
    trees_layer = city.sources.get("trees_arcgis")
    if trees_layer and not (data / "trees.geojsonl").exists():
        log.info("downloading trees")
        _fetch_arcgis_points(trees_layer, data / "trees.geojsonl")
    catastro_atom = city.sources.get("catastro_buildings_atom")
    if catastro_atom:
        log.info("downloading catastro building parts")
        fetch_catastro(catastro_atom, city.bbox, data / "catastro")


def clip(city: CityConfig, data: Path) -> Path:
    out = data / "city.osm.pbf"
    if shutil.which("osmium") is None:
        raise RuntimeError("osmium-tool not found: brew install osmium-tool")
    bbox = ",".join(str(v) for v in city.basemap_bbox)
    subprocess.run(["osmium", "extract", "-b", bbox, "-s", "smart", "--overwrite", "-o", str(out),
                    str(data / "extract.osm.pbf")], check=True)
    return out


def extra_sources(city: CityConfig) -> list[dict]:
    """Sources the city's facts come from besides the ones the build reads itself (a register checked by hand)."""
    return list(city.sources.get("others", []))


def build(city: CityConfig, root: Path, osm: Path | None, tiles: bool) -> int:
    data, out = root / "data" / city.id, root / "build" / city.id
    if osm is None:
        fetch(city, data)
        osm = clip(city, data)
    raw = extract(osm, city)
    if not box(*city.bbox).buffer(BBOX_SLACK_DEG).covers(raw.area):
        # what lies outside the bbox is not read, and the app thinks its people are elsewhere
        raise ValueError(f"{city.id}: the bbox does not hold the city's area, {tuple(round(v, 4) for v in raw.area.bounds)}")
    log.info("raw: %d courts, %d buildings", len(raw.courts), len(raw.buildings))

    catastro = None
    gml = sorted((data / "catastro").glob(f"*{PARTS_SUFFIX}")) if (data / "catastro").exists() else []
    if gml:
        catastro = [b for path in gml for b in load_catastro(path)]
        log.info("catastro: %d building parts from %d files", len(catastro), len(gml))
    else:
        log.info("catastro: unavailable")

    overrides = json.loads((city_dir(city.id, root) / "overrides.json").read_text(encoding="utf-8"))
    # courts placed from the photo count where mapped ones do: inside the city's area
    added = loose_added_courts(overrides)
    added_inside = [c for c in added if raw.area.contains(c.centroid)]
    if len(added_inside) < len(added):
        log.info("added courts: %d outside the city's area, left out", len(added) - len(added_inside))
    courts = infer_orientations(split_blocks(build_courts(raw, [c.centroid for c in added_inside if c.polygon is not None]))) + added_inside
    clubs = build_clubs(courts, raw.club_areas, raw.padel_places, raw.named_places)
    courts, clubs, warnings = apply_overrides(courts, clubs, overrides)
    log.info("residents' courts marked private: %d", mark_private(courts, clubs, raw.residential))
    number_courts(courts, clubs)
    # Buildings and trees are kept only where their shadows can reach a court.
    shade_area = court_shade_area(courts)
    shapely.prepare(shade_area)
    near = [b for b in raw.buildings if shade_area.intersects(b.geom)]
    log.info("buildings near courts: %d of %d", len(near), len(raw.buildings))
    wrong = set(overrides.get("hide_buildings", []))     # outlines the map draws where there is no building
    buildings = resolve_buildings([b for b in near if b.osm_id not in wrong], catastro, by_size=catastro is None)
    if (data / "trees.csv").exists() and city.sources.get("trees_csv_aged"):
        trees = load_trees_aged_csv(data / "trees.csv", shade_area, city.sources["trees_csv_aged"])
    elif (data / "trees.csv").exists() and city.sources.get("trees_csv_columns"):
        trees = load_trees_projected_csv(data / "trees.csv", shade_area, city.sources["trees_csv_columns"])
    elif (data / "trees.csv").exists():
        trees = load_trees(data / "trees.csv", shade_area)
    elif (data / "trees.geojsonl").exists():
        trees = load_trees_geojson(data / "trees.geojsonl", shade_area)
    else:
        trees = []

    today = dt.date.today().isoformat()
    sources = [{"name": "OpenStreetMap contributors", "licence": "ODbL", "date": today}]
    if trees:
        sources.append({"name": city.sources.get("trees_name", "City open data (trees)"),
                        "licence": city.sources.get("trees_licence", "CC BY 4.0"), "date": today})
    if catastro:
        sources.append({"name": "Dirección General del Catastro", "licence": "CC BY 4.0", "date": today})

    if overrides.get("add_courts") and city.sources.get("pnoa", True):
        # courts placed by hand from the aerial photo, unless the city's all come from one of its own (in "others")
        sources.append({"name": "Instituto Geográfico Nacional — PNOA", "licence": "CC BY 4.0", "date": today})
    sources.extend(extra_sources(city))
    write_pack(out, city, courts, clubs, buildings, trees, transit_points(raw), sources,
               amenities=build_amenities(clubs, raw, courts))
    if tiles:
        layers = export_layers(osm, city, data / "layers")
        build_tiles(layers, out / "basemap.pmtiles")
    write_report(courts, clubs, warnings, out / "report.md")
    for w in warnings:
        log.warning(w)
    log.info("pack written to %s", out)
    return 0


def fix(root: Path, report: str, write: bool) -> int:
    """A correction sent from the app: shown, and with `write` put into the city's overrides."""
    data = parse_fix(report)
    path = city_dir(data["city"], root) / "overrides.json"
    if not path.exists():
        raise ValueError(f"no such city: {data['city']}")
    overrides, notes = apply_fix(json.loads(path.read_text(encoding="utf-8")), data)
    for line in describe(data):
        print(line)
    for note in notes:
        print(f"  LOOK: {note}")
    if write:
        path.write_text(json.dumps(overrides, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"written to {path}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="padelpack")
    parser.add_argument("command", choices=["fetch", "build", "report", "index", "fix"])
    parser.add_argument("city", nargs="?", help="the city (not needed for index and fix)")
    parser.add_argument("--root", type=Path, default=DEFAULT_ROOT)
    parser.add_argument("--osm", type=Path, help="use this OSM file instead of fetching and clipping")
    parser.add_argument("--no-tiles", action="store_true")
    parser.add_argument("--base-url", help="index: where the pack files are served (default: the GitHub release)")
    parser.add_argument("--skip", help="index: cities whose files are not uploaded now, as they are published")
    parser.add_argument("--published", type=Path, help="index: the list as it is published (needed with --skip)")
    parser.add_argument("--report", type=Path, help="fix: a file with the report (default: standard input)")
    parser.add_argument("--write", action="store_true", help="fix: write it into the city's overrides, not only show it")
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    if args.command == "index":
        skip = (args.skip or "").split()
        if skip and not args.published:
            parser.error("--skip needs --published: the list says where the files of a skipped city are")
        published = json.loads(args.published.read_text(encoding="utf-8")) if args.published else None
        out = write_index(args.root, args.base_url or RELEASE_URL, skip, published)
        log.info("index written to %s", out)
        return 0
    if args.command == "fix":
        return fix(args.root, args.report.read_text(encoding="utf-8") if args.report else sys.stdin.read(), args.write)
    if not args.city:
        parser.error("a city is needed")
    city = load_city(args.city, args.root)
    if args.command == "fetch":
        fetch(city, args.root / "data" / city.id)
        return 0
    if args.command == "report":
        print((args.root / "build" / city.id / "report.md").read_text(encoding="utf-8"))
        return 0
    return build(city, args.root, args.osm, tiles=not args.no_tiles)
