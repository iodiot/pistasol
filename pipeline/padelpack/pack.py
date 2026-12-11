"""Writes the city pack read by the app: pack.sqlite + manifest.json."""
from __future__ import annotations

import datetime as dt
import json
import statistics
import sqlite3
from pathlib import Path

import shapely
from shapely.geometry import Point, box, mapping

from .city import CityConfig
from .amenities import Amenity
from .clubs import Club
from .geo import to_metric, to_wgs84, true_bearing
from .courts import Court
from .heights import Building
from .transit import TransitPoint
from .trees import Tree

SCHEMA = """
CREATE TABLE courts(id TEXT PRIMARY KEY, club_id TEXT, polygon_geojson TEXT, lon REAL, lat REAL,
  bearing_deg REAL, length_m REAL, width_m REAL, plausible INT, surface TEXT, lit INT, indoor INT,
  covered INT, access TEXT, fee INT, verified INT, number TEXT, number_estimated INT);
CREATE TABLE clubs(id TEXT PRIMARY KEY, name TEXT, lon REAL, lat REAL, address TEXT, phone TEXT,
  website TEXT, opening_hours TEXT, playtomic_url TEXT, note_json TEXT, verified INT, aliases_json TEXT,
  courts_total INT, courts_under_roof INT);
CREATE TABLE buildings(rowid INTEGER PRIMARY KEY, id TEXT, footprint_wkb BLOB, height_m REAL,
  height_source TEXT, is_roof INT);
CREATE VIRTUAL TABLE buildings_rtree USING rtree(rowid, min_lon, max_lon, min_lat, max_lat);
CREATE TABLE trees(rowid INTEGER PRIMARY KEY, id TEXT, lon REAL, lat REAL, height_m REAL, canopy_radius_m REAL);
CREATE VIRTUAL TABLE trees_rtree USING rtree(rowid, min_lon, max_lon, min_lat, max_lat);
CREATE TABLE transit(id TEXT PRIMARY KEY, kind TEXT, name TEXT, lon REAL, lat REAL, lines TEXT);
CREATE TABLE club_amenities(club_id TEXT, kind TEXT, count INT, nearest_m REAL, source TEXT, PRIMARY KEY(club_id, kind));
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);
"""

SIMPLIFY_TOLERANCE_M = 0.5


def _r(v: float) -> float:
    return round(v, 7)


def _b(v: bool | None) -> int | None:
    return None if v is None else int(v)


def _simplify(geom):
    simple = to_wgs84(to_metric(geom).simplify(SIMPLIFY_TOLERANCE_M, preserve_topology=True))
    return simple if not simple.is_empty else geom


def _version(out_dir: Path) -> str:
    today = dt.date.today().strftime("%Y%m%d")
    manifest = out_dir / "manifest.json"
    if manifest.exists():
        old = json.loads(manifest.read_text()).get("version", "")
        day, _, n = old.partition(".")
        if day == today and n.isdigit():
            return f"{today}.{int(n) + 1}"
    return f"{today}.1"


def write_pack(out_dir: Path, city: CityConfig, courts: list[Court], clubs: list[Club], buildings: list[Building],
               trees: list[Tree], transit: list[TransitPoint], sources: list[dict],
               amenities: list[Amenity] | None = None) -> Path:
    out_dir.mkdir(parents=True, exist_ok=True)
    version = _version(out_dir)
    db_path = out_dir / "pack.sqlite"
    db_path.unlink(missing_ok=True)
    db = sqlite3.connect(db_path)
    db.executescript(SCHEMA)

    club_of = {cid: club.id for club in clubs for cid in club.court_ids}
    db.executemany("INSERT INTO courts VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", [
        (c.id, club_of.get(c.id),
         json.dumps(mapping(shapely.set_precision(c.polygon, 1e-7))) if c.polygon is not None else None,
         _r(c.centroid.x), _r(c.centroid.y),
         None if c.bearing_deg is None else round(true_bearing(c.bearing_deg, c.centroid), 2), c.length_m, c.width_m, int(c.plausible), c.surface,
         _b(c.lit), _b(c.indoor), _b(c.covered), c.access, _b(c.fee), int(c.verified), c.number,
         int(c.number_estimated)) for c in courts])
    db.executemany("INSERT INTO clubs VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)", [
        (c.id, c.name, _r(c.centroid.x), _r(c.centroid.y), c.address, c.phone, c.website, c.opening_hours,
         c.playtomic_url, json.dumps(c.note, ensure_ascii=False) if c.note else None, int(c.verified),
         json.dumps(c.aliases, ensure_ascii=False) if c.aliases else None, c.courts_total, c.courts_under_roof)
        for c in clubs])
    for i, b in enumerate(buildings, start=1):
        geom = shapely.set_precision(_simplify(b.footprint), 1e-7)
        db.execute("INSERT INTO buildings VALUES (?,?,?,?,?,?)",
                   (i, b.id, shapely.to_wkb(geom), round(b.height_m, 2), b.height_source, int(b.is_roof)))
        x1, y1, x2, y2 = geom.bounds
        db.execute("INSERT INTO buildings_rtree VALUES (?,?,?,?,?)", (i, x1, x2, y1, y2))
    for i, t in enumerate(trees, start=1):
        db.execute("INSERT INTO trees VALUES (?,?,?,?,?,?)",
                   (i, t.id, _r(t.point.x), _r(t.point.y), t.height_m, t.canopy_radius_m))
        db.execute("INSERT INTO trees_rtree VALUES (?,?,?,?,?)", (i, t.point.x, t.point.x, t.point.y, t.point.y))
    db.executemany("INSERT INTO transit VALUES (?,?,?,?,?,?)", [
        (p.id, p.kind, p.name, _r(p.point.x), _r(p.point.y), p.lines) for p in transit])
    db.executemany("INSERT INTO club_amenities VALUES (?,?,?,?,?)", [
        (a.club_id, a.kind, a.count, a.nearest_m, a.source) for a in (amenities or [])])
    db.executemany("INSERT INTO meta VALUES (?,?)", [("city", city.id), ("version", version), ("timezone", city.timezone)])
    db.commit()
    db.execute("VACUUM")
    db.close()

    # the map opens on the median court: the middle of the bbox can be fields (València's area runs far south)
    if city.center:
        centre = Point(city.center)
    elif courts:
        centre = Point(statistics.median(c.centroid.x for c in courts), statistics.median(c.centroid.y for c in courts))
    else:
        centre = box(*city.bbox).centroid
    counts = {"courts": len(courts), "clubs": len(clubs), "buildings": len(buildings), "trees": len(trees),
              "transit": len(transit),
              "buildings_default_height": sum(b.height_source == "default" for b in buildings)}
    manifest = {"city": city.id, "name": city.name, "version": version, "bbox": list(city.bbox),
                "center": [_r(centre.x), _r(centre.y)], "timezone": city.timezone, "counts": counts,
                "sources": sources}
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return out_dir
