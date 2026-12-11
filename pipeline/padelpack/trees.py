"""Street trees from a city's open inventory: Barcelona's sizes are estimated from its tree categories, València's
come from the height and crown classes it records, Madrid's from the height it records."""
from __future__ import annotations

import csv
import json
import re
from dataclasses import dataclass
from pathlib import Path
from typing import Literal

import shapely
from shapely.geometry import Point
from shapely.geometry.base import BaseGeometry

# (height_m, canopy_radius_m). In the inventory PRIMERA holds the smallest species and
# EXEMPLAR the largest (mostly plane trees), so sizes grow along this order.
CATEGORY_SIZE = {
    "PRIMERA": (6.0, 2.5),
    "SEGONA": (10.0, 3.5),
    "TERCERA": (15.0, 5.0),
    "EXEMPLAR": (20.0, 6.0),
}
PALM_SIZE = (12.0, 2.0)
UNKNOWN_SIZE = (8.0, 2.5)


@dataclass(frozen=True)
class Tree:
    id: str
    point: Point  # WGS84
    height_m: float
    canopy_radius_m: float
    canopy_source: Literal["bcn_category_estimate", "inventory_classes", "height_estimate"] = "bcn_category_estimate"


def _size(row: dict[str, str]) -> tuple[float, float]:
    if "PALMERA" in row.get("tipus_element", "").upper():
        return PALM_SIZE
    return CATEGORY_SIZE.get(row.get("categoria_arbrat", "").strip().upper(), UNKNOWN_SIZE)


def load_trees(csv_path: Path, boundary: BaseGeometry) -> list[Tree]:
    shapely.prepare(boundary)
    trees = []
    with open(csv_path, encoding="utf-8", newline="") as fh:
        for row in csv.DictReader(fh):
            try:
                point = Point(float(row["longitud"]), float(row["latitud"]))
            except (KeyError, ValueError):
                continue
            if not boundary.contains(point):
                continue
            height, radius = _size(row)
            trees.append(Tree(row["codi"], point, height, radius))
    return trees


_RANGE = re.compile(r"(\d+(?:[.,]\d+)?)\s*[/-]\s*(\d+(?:[.,]\d+)?)")
_ABOVE = re.compile(r">\s*(\d+(?:[.,]\d+)?)")


def _class_metres(text: str | None) -> float | None:
    """The middle of a size class: "4/8" and "4 - 8m" are 6 m, ">12" is 14 m; nil for "SD" (no data) or nothing."""
    if not text:
        return None
    if m := _RANGE.search(text):
        return (float(m.group(1).replace(",", ".")) + float(m.group(2).replace(",", "."))) / 2
    if m := _ABOVE.search(text):
        return float(m.group(1).replace(",", ".")) + 2
    return None


def load_trees_geojson(path: Path, boundary: BaseGeometry) -> list[Tree]:
    """Trees from GeoJSON features, one per line, with height (`altura`) and crown diameter (`copa`) classes in
    metres, as València's inventory gives them; a missing class falls back to a middling tree."""
    shapely.prepare(boundary)
    trees = []
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            f = json.loads(line)
            try:
                lon, lat = f["geometry"]["coordinates"][:2]
            except (KeyError, TypeError, ValueError):
                continue
            point = Point(lon, lat)
            if not boundary.contains(point):
                continue
            p = f.get("properties") or {}
            height, crown = _class_metres(p.get("altura")), _class_metres(p.get("copa"))
            trees.append(Tree(str(p.get("objectid")), point,
                              height if height is not None else UNKNOWN_SIZE[0],
                              max(1.0, crown / 2) if crown is not None else UNKNOWN_SIZE[1],
                              canopy_source="inventory_classes"))
    return trees


# A tree this low casts no shade worth drawing on a court.
MIN_TREE_HEIGHT_M = 2.0


def _crown_radius_from_height(height_m: float) -> float:
    """Crown radius when only the height is known: about a quarter of the height, within what street trees reach."""
    return min(6.0, max(1.0, 0.25 * height_m + 0.5))


def load_trees_projected_csv(path: Path, boundary: BaseGeometry, columns: dict[str, str]) -> list[Tree]:
    """Trees from a CSV in a projected system with a recorded height (Madrid's inventory). `columns` names the id,
    x, y and height columns, the coordinates' `crs` and the `delimiter`; a missing height is a middling tree."""
    from pyproj import Transformer
    to_wgs84 = Transformer.from_crs(columns["crs"], "EPSG:4326", always_xy=True)
    shapely.prepare(boundary)
    trees = []
    with open(path, encoding="utf-8-sig", newline="") as fh:
        for row in csv.DictReader(fh, delimiter=columns.get("delimiter", ",")):
            try:
                x, y = float(row[columns["x"]].replace(",", ".")), float(row[columns["y"]].replace(",", "."))
            except (KeyError, ValueError, AttributeError):
                continue
            point = Point(*to_wgs84.transform(x, y))
            if not boundary.contains(point):
                continue
            raw = (row.get(columns["height"]) or "").strip().replace(",", ".")
            try:
                height = float(raw) if raw else None
            except ValueError:
                height = None
            if height is not None and height < MIN_TREE_HEIGHT_M:
                continue
            h = height if height is not None else UNKNOWN_SIZE[0]
            trees.append(Tree(str(row[columns["id"]]), point, h, _crown_radius_from_height(h),
                              canopy_source="height_estimate"))
    return trees


# About how tall a street tree is after so many years: (its age from, metres).
_HEIGHT_BY_AGE = ((81, 20.0), (51, 18.0), (41, 15.0), (31, 13.0), (21, 10.0), (11, 7.0), (0, 4.0))
# Kinds that stay small, and those that grow narrow.
_SMALL = {"camellia", "lagerstroemia", "cercis", "prunus", "ligustrum", "laurus", "pittosporum", "callistemon", "nerium",
          "hibiscus", "malus", "pyrus", "crataegus", "photinia", "syringa", "olea", "arbutus", "citrus", "sambucus"}
_PALMS = {"phoenix", "washingtonia", "trachycarpus", "chamaerops", "butia", "syagrus", "jubaea", "livistona", "brahea"}
_NARROW = {"cupressus", "thuja", "chamaecyparis", "taxus"}
_SMALL_HEIGHT_M = 5.0
_NARROW_RADIUS_M = 1.5


def load_trees_aged_csv(path: Path, boundary: BaseGeometry, crs: str) -> list[Tree]:
    """Trees from Porto's inventory, which records each one's kind and age, not its size: that is estimated."""
    from pyproj import Transformer
    to_wgs84 = Transformer.from_crs(crs, "EPSG:4326", always_xy=True)
    shapely.prepare(boundary)
    trees = []
    with open(path, encoding="utf-8-sig", newline="") as fh:
        for row in csv.DictReader(fh, quotechar="'"):
            try:
                x, y = (float(v) for v in row["esriGeometryPoint"].split(","))
            except (KeyError, ValueError, AttributeError):
                continue
            point = Point(*to_wgs84.transform(x, y))
            if not boundary.contains(point):
                continue
            kind = (row.get("Espécie da árvore") or "").split(" ")[0].lower()
            age = re.search(r"\d+", row.get("Idade da árvore") or "")
            height = next(h for a, h in _HEIGHT_BY_AGE if int(age.group()) >= a) if age else UNKNOWN_SIZE[0]
            if kind in _SMALL:
                height = min(height, _SMALL_HEIGHT_M)
            radius = _NARROW_RADIUS_M if kind in _NARROW else _crown_radius_from_height(height)
            if kind in _PALMS:
                height, radius = PALM_SIZE
            trees.append(Tree(str(row["objectid"]), point, height, radius, canopy_source="height_estimate"))
    return trees
