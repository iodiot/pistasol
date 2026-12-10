"""padelpack fetch|build|report <city>"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import logging
import shutil
import subprocess
from pathlib import Path

import requests
from shapely.ops import unary_union

from .amenities import build_amenities
from .basemap import export_layers
from .catastro import PARTS_SUFFIX, fetch_catastro
from .city import CityConfig, city_dir, load_city
from .clubs import build_clubs
from .courts import build_courts
from .geo import to_metric
from .heights import load_catastro, resolve_buildings
from .osm import extract
from .overrides import apply_overrides
from .pack import write_pack
from .report import write_report
from .tiles import build_tiles
from .transit import transit_points
from .trees import load_trees

log = logging.getLogger("padelpack")
# Buildings this close to a court keep their detailed Catastro parts; the app cuts shadows at the same length.
COURT_DETAIL_RADIUS_M = 300.0
DEFAULT_ROOT = Path(__file__).resolve().parents[2]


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


def fetch(city: CityConfig, data: Path) -> None:
    extract_path = data / "extract.osm.pbf"
    if not extract_path.exists():
        log.info("downloading %s", city.osm_extract_url)
        _download(city.osm_extract_url, extract_path)
    trees_url = city.sources.get("trees_csv")
    if trees_url and not (data / "trees.csv").exists():
        log.info("downloading trees")
        _download(trees_url, data / "trees.csv")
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


def build(city: CityConfig, root: Path, osm: Path | None, tiles: bool) -> int:
    data, out = root / "data" / city.id, root / "build" / city.id
    if osm is None:
        fetch(city, data)
        osm = clip(city, data)
    raw = extract(osm, city)
    log.info("raw: %d courts, %d buildings", len(raw.courts), len(raw.buildings))

    catastro = None
    gml = sorted((data / "catastro").glob(f"*{PARTS_SUFFIX}")) if (data / "catastro").exists() else []
    if gml:
        catastro = [b for path in gml for b in load_catastro(path)]
        log.info("catastro: %d building parts from %d files", len(catastro), len(gml))
    else:
        log.info("catastro: unavailable")

    courts = build_courts(raw)
    clubs = build_clubs(courts, raw.club_areas, raw.padel_places)
    overrides = json.loads((city_dir(city.id, root) / "overrides.json").read_text(encoding="utf-8"))
    courts, clubs, warnings = apply_overrides(courts, clubs, overrides)
    detail_area = None
    if catastro and courts:
        detail_area = unary_union([to_metric(c.centroid).buffer(COURT_DETAIL_RADIUS_M) for c in courts])
    buildings = resolve_buildings(raw.buildings, catastro, detail_area)
    trees = load_trees(data / "trees.csv", raw.shade_area if raw.shade_area is not None else raw.boundary) if (data / "trees.csv").exists() else []

    today = dt.date.today().isoformat()
    sources = [{"name": "OpenStreetMap contributors", "licence": "ODbL", "date": today}]
    if trees:
        sources.append({"name": "Ajuntament de Barcelona — Open Data BCN", "licence": "CC BY 4.0", "date": today})
    if catastro:
        sources.append({"name": "Dirección General del Catastro", "licence": "CC BY 4.0", "date": today})

    write_pack(out, city, courts, clubs, buildings, trees, transit_points(raw), sources,
               amenities=build_amenities(clubs, raw))
    if tiles:
        layers = export_layers(osm, city, data / "layers")
        build_tiles(layers, out / "basemap.pmtiles")
    write_report(courts, clubs, warnings, out / "report.md")
    for w in warnings:
        log.warning(w)
    log.info("pack written to %s", out)
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="padelpack")
    parser.add_argument("command", choices=["fetch", "build", "report"])
    parser.add_argument("city")
    parser.add_argument("--root", type=Path, default=DEFAULT_ROOT)
    parser.add_argument("--osm", type=Path, help="use this OSM file instead of fetching and clipping")
    parser.add_argument("--no-tiles", action="store_true")
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    city = load_city(args.city, args.root)
    if args.command == "fetch":
        fetch(city, args.root / "data" / city.id)
        return 0
    if args.command == "report":
        print((args.root / "build" / city.id / "report.md").read_text(encoding="utf-8"))
        return 0
    return build(city, args.root, args.osm, tiles=not args.no_tiles)
