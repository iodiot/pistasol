"""Building heights: OSM height → OSM levels → Catastro floors → default."""
from __future__ import annotations

import xml.etree.ElementTree as ET
from dataclasses import dataclass
from pathlib import Path
from typing import Literal

from shapely.geometry import Polygon
from shapely.geometry.base import BaseGeometry
from shapely.strtree import STRtree

from .geo import to_metric
from .numbers import parse_levels, parse_metres
from .osm import RawFeature

LEVEL_HEIGHT_M = 3.2
DEFAULT_HEIGHT_M = 12.0
ROOF_DEFAULT_HEIGHT_M = 4.0
CATASTRO_OVERLAP_SHARE = 0.6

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
        if _local(elem.tag) != "Building":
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


def resolve_buildings(buildings: list[RawFeature], catastro: list[CatastroBuilding] | None) -> list[Building]:
    cat_tree = STRtree([c.footprint for c in catastro]) if catastro else None
    result = []
    for f in buildings:
        is_roof = f.tags.get("building") == "roof"
        found = _osm_height(f.tags)
        if found is None and is_roof:
            found = (ROOF_DEFAULT_HEIGHT_M, "default")
        if found is None and cat_tree is not None:
            metric = to_metric(f.geom)
            for i in cat_tree.query(metric):
                cat = catastro[int(i)]
                if cat.footprint.intersection(metric).area >= CATASTRO_OVERLAP_SHARE * metric.area:
                    found = (cat.floors_above_ground * LEVEL_HEIGHT_M, "catastro_floors")
                    break
        height, source = found or (DEFAULT_HEIGHT_M, "default")
        result.append(Building(f.osm_id, f.geom, height, source, is_roof))
    return result
