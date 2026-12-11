"""Building heights: OSM height → OSM levels → Catastro building parts → default.

An OSM outline with no height is replaced by the Catastro building parts inside it, merged by floor count:
a block mapped as one outline often hides a low courtyard between tall wings."""
from __future__ import annotations

import re
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from pathlib import Path
from typing import Literal

from pyproj import Transformer
from shapely.geometry import Polygon, box
from shapely.geometry.base import BaseGeometry
from shapely.ops import unary_union
from shapely.strtree import STRtree

from .geo import METRIC_CRS, to_metric, to_wgs84
from .numbers import parse_levels, parse_metres
from .osm import RawFeature

LEVEL_HEIGHT_M = 3.2
DEFAULT_HEIGHT_M = 12.0
ROOF_DEFAULT_HEIGHT_M = 4.0
# Where no cadastre fills the gaps: a shed, a house, anything larger (footprint up to so many m2, height).
HEIGHT_BY_SIZE = ((60.0, 4.0), (250.0, 7.0), (float("inf"), 10.0))
# What is left of a building once the parts drawn inside it are cut out: less than this share of it is drawing error.
REST_MIN_SHARE = 0.1
REST_MIN_WIDTH_M = 1.0
CATASTRO_INSIDE_SHARE = 0.5  # a part belongs to an outline when at least this share of it lies inside

HeightSource = Literal["osm_height", "osm_levels", "catastro_floors", "default"]


@dataclass(frozen=True)
class CatastroBuilding:
    footprint: Polygon  # EPSG:25831
    floors_above_ground: int


@dataclass(frozen=True)
class Building:
    id: str
    footprint: BaseGeometry  # WGS84
    height_m: float
    height_source: HeightSource
    is_roof: bool


def _local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


_SRS = re.compile(r"EPSG::?(\d+)")


def load_catastro(path: Path) -> list[CatastroBuilding]:
    """Building parts with their floor count, in the pipeline's metric CRS. Each province's cadastre is in its own
    UTM zone (Barcelona 31N, València 30N): coordinates in another zone are moved into ours."""
    result = []
    transform = None
    for _, elem in ET.iterparse(path, events=("end",)):
        if _local(elem.tag) not in ("Building", "BuildingPart"):
            continue
        floors = pos = None
        for child in elem.iter():
            name = _local(child.tag)
            if name == "numberOfFloorsAboveGround" and child.text and child.text.strip().isdigit():
                floors = int(child.text.strip())
            elif name == "posList" and pos is None and child.text:
                pos = [float(v) for v in child.text.split()]
            if transform is None and (srs := child.get("srsName")) and (m := _SRS.search(srs)):
                epsg = f"EPSG:{m.group(1)}"
                transform = False if epsg == METRIC_CRS else Transformer.from_crs(epsg, METRIC_CRS, always_xy=True)
        if floors and pos and len(pos) >= 6:
            xs, ys = pos[0::2], pos[1::2]
            if transform:
                xs, ys = transform.transform(xs, ys)
            result.append(CatastroBuilding(Polygon(list(zip(xs, ys))), floors))
        elem.clear()
    return result


def _osm_height(tags: dict[str, str]) -> tuple[float, HeightSource] | None:
    height = parse_metres(tags.get("height"))
    if height is not None:
        return height, "osm_height"
    levels = parse_levels(tags.get("building:levels"))
    if levels is not None:
        roof = parse_levels(tags.get("roof:levels")) or 0.0
        return (levels + roof * 0.5) * LEVEL_HEIGHT_M, "osm_levels"
    return None


def resolve_buildings(buildings: list[RawFeature], catastro: list[CatastroBuilding] | None,
                      by_size: bool = False) -> list[Building]:
    cat_tree = STRtree([c.footprint for c in catastro]) if catastro else None
    part_features = [f for f in buildings if _is_part(f)]
    parts_m = [p if (p := to_metric(f.geom)).is_valid else p.buffer(0) for f in part_features]
    part_tree = STRtree(parts_m)
    result = []
    for f in buildings:
        is_roof = f.tags.get("building") == "roof"
        found = _osm_height(f.tags)
        if found is None and is_roof:
            found = (ROOF_DEFAULT_HEIGHT_M, "default")
        if found is None and cat_tree is not None:
            parts = _catastro_parts(to_metric(f.geom), catastro, cat_tree)
            if parts:
                by_floors: dict[int, list[BaseGeometry]] = {}
                for part in parts:
                    by_floors.setdefault(part.floors_above_ground, []).append(part.footprint)
                n = 0
                for floors in sorted(by_floors):
                    for shape in _merge_without_holes(by_floors[floors]):
                        n += 1
                        result.append(Building(f"{f.osm_id}#{n}", to_wgs84(shape), floors * LEVEL_HEIGHT_M,
                                               "catastro_floors", False))
                continue
        if found is None and by_size:
            area = to_metric(f.geom).area
            found = (next(h for most, h in HEIGHT_BY_SIZE if area <= most), "default")
        height, source = found or (DEFAULT_HEIGHT_M, "default")
        pieces = [f.geom] if is_roof or _is_part(f) else _outside_its_parts(f.geom, parts_m, part_tree)
        for n, piece in enumerate(pieces, 1):
            result.append(Building(f.osm_id if len(pieces) == 1 else f"{f.osm_id}#{n}", piece, height, source, is_roof))
    return result


def _is_part(f: RawFeature) -> bool:
    """A part of a building drawn on its own, with its own height."""
    return f.tags.get("building:part", "no") not in ("no", "roof") and _osm_height(f.tags) is not None


def _outside_its_parts(outline: BaseGeometry, parts: list[BaseGeometry], tree: STRtree) -> list[BaseGeometry]:
    """The pieces of a building not drawn as parts of it, none when the parts are the whole building.

    A building's outline carries the height of its highest part: where its low parts are drawn, theirs counts."""
    whole = to_metric(outline)
    if not whole.is_valid:
        whole = whole.buffer(0)
    inside = [parts[int(i)] for i in tree.query(whole, predicate="intersects")]
    inside = [p for p in inside if p.intersection(whole).area >= CATASTRO_INSIDE_SHARE * p.area]
    if not inside:
        holes = any(g.interiors for g in getattr(whole, "geoms", [whole]) if g.geom_type == "Polygon")
        return [to_wgs84(p) for g in getattr(whole, "geoms", [whole]) for p in _without_holes(g)] if holes else [outline]
    rest = whole.difference(unary_union(inside)).buffer(-REST_MIN_WIDTH_M / 2).buffer(REST_MIN_WIDTH_M / 2, join_style="mitre")
    if rest.area < REST_MIN_SHARE * whole.area:
        return []
    return [to_wgs84(piece) for poly in getattr(rest, "geoms", [rest]) for piece in _without_holes(poly)]


def _without_holes(poly: Polygon) -> list[Polygon]:
    """A polygon cut into pieces that have no holes: the app reads outer rings only."""
    if not poly.interiors:
        return [poly]
    x = Polygon(poly.interiors[0]).centroid.x
    x0, y0, x1, y1 = poly.bounds
    pieces = []
    for half in (box(x0, y0, x, y1), box(x, y0, x1, y1)):
        cut = poly.intersection(half)
        pieces += [p for g in getattr(cut, "geoms", [cut]) if g.geom_type == "Polygon" for p in _without_holes(g)]
    return pieces


def _merge_without_holes(footprints: list[BaseGeometry]) -> list[BaseGeometry]:
    """Union of parts of one height. A merged polygon that would enclose a hole (wings around a courtyard)
    is given back as its separate parts instead: the app reads outer rings only and would fill the hole."""
    merged = unary_union(footprints)
    solid, parts = [], []
    for poly in getattr(merged, "geoms", [merged]):
        if poly.is_empty:
            continue
        if poly.interiors:
            parts.extend(p for p in footprints if p.intersects(poly) and p.intersection(poly).area > 0)
        else:
            solid.append(poly)
    return ([unary_union(solid)] if solid else []) + parts


def _catastro_parts(outline: BaseGeometry, catastro: list[CatastroBuilding], tree: STRtree) -> list[CatastroBuilding]:
    if not outline.is_valid:
        outline = outline.buffer(0)
    parts = []
    for i in sorted(int(i) for i in tree.query(outline)):
        part = catastro[i]
        if part.footprint.is_valid and part.footprint.area > 0 \
                and part.footprint.intersection(outline).area >= CATASTRO_INSIDE_SHARE * part.footprint.area:
            parts.append(part)
    return parts
