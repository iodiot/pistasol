"""Building heights: OSM height → OSM levels → Catastro building parts → default.

Near courts, an OSM outline with no height is replaced by the Catastro building parts inside it, merged
by floor count: a block mapped as one outline often hides a low courtyard between tall wings. Elsewhere
the outline stays and takes the parts' area-weighted height, which is enough for the map's shadows."""
from __future__ import annotations

import xml.etree.ElementTree as ET
from dataclasses import dataclass
from pathlib import Path
from typing import Literal

from shapely.geometry import Polygon
from shapely.geometry.base import BaseGeometry
from shapely.ops import unary_union
import shapely
from shapely.strtree import STRtree

from .geo import to_metric, to_wgs84
from .numbers import parse_levels, parse_metres
from .osm import RawFeature

LEVEL_HEIGHT_M = 3.2
DEFAULT_HEIGHT_M = 12.0
ROOF_DEFAULT_HEIGHT_M = 4.0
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


def load_catastro(path: Path) -> list[CatastroBuilding]:
    result = []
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
        if floors and pos and len(pos) >= 6:
            coords = list(zip(pos[0::2], pos[1::2]))
            result.append(CatastroBuilding(Polygon(coords), floors))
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
                      detail_area: BaseGeometry | None = None) -> list[Building]:
    """detail_area (EPSG:25831): where outlines are split into Catastro parts; None means everywhere."""
    cat_tree = STRtree([c.footprint for c in catastro]) if catastro else None
    if detail_area is not None:
        shapely.prepare(detail_area)
    result = []
    for f in buildings:
        is_roof = f.tags.get("building") == "roof"
        found = _osm_height(f.tags)
        if found is None and is_roof:
            found = (ROOF_DEFAULT_HEIGHT_M, "default")
        if found is None and cat_tree is not None:
            outline = to_metric(f.geom)
            parts = _catastro_parts(outline, catastro, cat_tree)
            if parts and (detail_area is None or detail_area.intersects(outline)):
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
            if parts:
                area = sum(p.footprint.area for p in parts)
                found = (sum(p.floors_above_ground * p.footprint.area for p in parts) / area * LEVEL_HEIGHT_M,
                         "catastro_floors")
        height, source = found or (DEFAULT_HEIGHT_M, "default")
        result.append(Building(f.osm_id, f.geom, height, source, is_roof))
    return result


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
